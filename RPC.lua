-- Define the global revelnauts_pixel_converter container variable where the plugin state is retained while Aseprite is open
if revelnauts_pixel_converter == nil then
	revelnauts_pixel_converter = {}
end

if revelnauts_pixel_converter[app.sprite.id] == nil then
	revelnauts_pixel_converter[app.sprite.id] = {
		width = 0, -- width and height are set to default values below with set_width and set_height
		height = 0,
		lock_ratio = true,
		tiled_mode = "none",

		brightness = 0,
		contrast = 0,
		hue = 0,
		saturation = 0,
		value = 0,

		blur_amount = 0,
		denoise_amount = 2,
		downsampling_quality = 3,
		
		palette_path = app.fs.joinPath(app.fs.userConfigPath, "palettes", "default.ase"),
		color_limit = 0,
		color_closeness = "default",

		preview = true,
		fit_on_screen = true,
		preview_delay_ms = 300
	}
end

local DOWNSAMPLE_QUALITY_MIN <const> = 0
local DOWNSAMPLE_QUALITY_MAX <const> = 6
local BLUR_AMOUNT_MIN <const> = 0
local BLUR_AMOUNT_MAX <const> = 6
local DENOISE_AMOUNT_MIN <const> = 0
local DENOISE_AMOUNT_MAX <const> = 8

local BLUR_PASS_WIDTH <const> = 512
local DEFAULT_WIDTH <const> = 64
local DEFAULT_HEIGHT <const> = 64

-- Create short alias for convenience
local rpc = revelnauts_pixel_converter[app.sprite.id]

-- Track if the effect has been applied.
-- Used to check if we need to undo changes in instant preview mode.
local preview_applied = false

-- Tracks if OK or Apply has been pressed and we want to keep the changes.
local effect_applied = false

-- Use a Timer to delay applying the effect for preview so the dialog runs smoothly
local preview_timer = nil

local original_width = app.sprite.width
local original_height = app.sprite.height
local original_aspect_ratio = original_width / original_height
local original_tiled_mode = app.preferences.document(app.sprite).tiled.mode

-----------------------------
-- Declare local functions --
-----------------------------

local validate_parameters
local preview
local apply_effect
local cancel_effect
local update_dialog_size_fields
local set_width
local set_height
local blur_image
local add_color_before_index
local autofit
local set_tiled_mode_view

----------------------------
-- Define local functions --
----------------------------

function apply_effect()
	cancel_effect()

	if validate_parameters() then
		app.transaction(
			function()
				app.command.ChangePixelFormat {
					ui = false,
					format = "rgb"
				}

				set_tiled_mode_view(rpc.tiled_mode)
				
				-- The downsampling stage is repeated depending on the quality chosen. Example:
				-- chosen downsampling quality is 4 and chosen width is 100, the image will be resized as follows:
				-- width -> 800
				-- width -> 400
				-- width -> 200
				-- width -> 100
				
				-- If blurring is used, the size might change before getting to the downsampling pass
				local processed_width = original_width
				local processed_height = original_height

				-- Blur pass
				if rpc.blur_amount > 0 or rpc.denoise_amount then
					processed_width = math.max(rpc.width, BLUR_PASS_WIDTH)
					processed_width = math.min(processed_width, original_width)
					processed_height = (processed_width / rpc.width) * rpc.height
					app.command.SpriteSize{
						ui = false,
						width = processed_width,
						height = processed_height,
						method = "bilinear"
					}
					blur_image(rpc.blur_amount)
					denoise_image(rpc.denoise_amount)
				end

				-- Downsampling pass
				if rpc.downsampling_quality > 0 then
					local iteration = 0
					while iteration < rpc.downsampling_quality do
						local power = rpc.downsampling_quality - (iteration + 1)
						local iteration_width = rpc.width * (2 ^ power)
						local iteration_height = rpc.height * (2 ^ power)
						
						local max_width = original_width
						if iteration_width < processed_width and iteration_height < processed_height then
							app.command.SpriteSize{
								ui = false,
								width = iteration_width,
								height = iteration_height,
								method = "bilinear"
							}
						end

						iteration = iteration + 1
					end
				else
					app.command.SpriteSize{
						ui = false,
						width = rpc.width,
						height = rpc.height,
						method = "nearest"
					}
				end

				app.command.BrightnessContrast {
					ui = false,
					brightness = rpc.brightness,
					contrast = rpc.contrast
				}

				app.command.HueSaturation {
					ui = false,
					mode = "hsv",
					hue = rpc.hue,
					saturation = rpc.saturation,
					value = rpc.value
				}

				if rpc.color_limit > 0 then
					app.command.ColorQuantization {
						ui = false,
						withAlpha = false,
						maxColors = rpc.color_limit,
						algorithm = "octree"
					}

					app.command.ChangePixelFormat{
						ui = false,
						format = "indexed",
						rgbmap = "octree",
						fitCriteria = "rgb"
					}

					app.command.ChangePixelFormat {
						ui = false,
						format = "rgb"
					}
				end

				app.command.LoadPalette{
					ui = false,
					filename = rpc.palette_path
				}
				
				-- Add a transparecy entry as the first color in the palette
				-- TODO: Make sure this works with loaded image sequences
				add_color_before_index(app.sprite.palettes[1], 0, Color(0, 0, 0, 0))

				app.command.ChangePixelFormat{
					ui = false,
					format = "indexed",
					rgbmap = "octree",
					fitCriteria = rpc.color_closeness
				}

				app.command.ChangePixelFormat {
					ui = false,
					format = "rgb"
				}

				preview_applied = true
			end
		)
	end
end

function cancel_effect()
	-- Undo previous effect if it has already been applied
	if preview_applied == true then
		app.command.Undo()
	end
	preview_applied = false
end

function validate_parameters()
	if Palette{fromFile = rpc.palette_path} == nil then
		return false
	end

	return true
end

function preview(wait, oncompletion)
	-- print(wait)
	if wait == nil then
		wait = true
	end
	if rpc.preview == true then
		if preview_timer ~= nil then
			preview_timer:stop()
		end
		if wait == true then
			preview_timer = Timer{
				interval = rpc.preview_delay_ms / 1000.0,
				ontick = function()
					apply_effect()
					preview_timer:stop()
					if oncompletion then
						oncompletion()
					end
				end
			}
			preview_timer:start()
		else
			apply_effect()
		end
	end
end

function update_dialog_size_fields(dialog)
	dialog:modify{
		id = "width",
		text = tostring(rpc.width)
	}
	dialog:modify{
		id = "height",
		text = tostring(rpc.height)
	}
end

function set_width(width)
	rpc.width = width
	if rpc.lock_ratio then
		rpc.height = math.floor(rpc.width / original_aspect_ratio)
	end
end

function set_height(height)
	rpc.height = height
	if rpc.lock_ratio then
		rpc.width = math.floor(rpc.height * original_aspect_ratio)
	end
end

function blur_image(amount)
	if amount > 0 then
		local matrix = "blur-3x3-hard"
		if amount == 2 then
			matrix = "blur-3x3"
		elseif amount == 3 then
			matrix = "blur-5x5"
		elseif amount == 4 then
			matrix = "blur-7x7"
		elseif amount == 5 then
			matrix = "blur-9x9"
		elseif amount == 6 then
			matrix = "blur-17x17"
		end
		app.command.ConvolutionMatrix{
			ui = false,
			tiledMode = rpc.tiled_mode,
			fromResource = matrix
		}
	end
end

function denoise_image(amount)
	if amount > 0 then
		app.command.Despeckle{
			ui = false,
			width = 1 + amount,
			height = 1 + amount,
			tiledMode = rpc.tiled_mode
		}
	end
end

function add_color_before_index(palette, index, color)
	palette:resize(#palette + 1)
	local i = #palette - 1
	while i > index do
		palette:setColor(i, palette:getColor(i - 1))
		i = i - 1
	end
	palette:setColor(index, color)
end

function autofit()
	if rpc.fit_on_screen then
		app.command.FitScreen()
	end
end

function set_tiled_mode_view(mode)
	if mode ~= app.preferences.document(app.sprite).tiled.mode then
		app.command.TiledMode{
			axis = mode
		}
	end
end

------------------------
-- Begin main script  --
------------------------

-- Initialize width with the set_width function so that it also automatically sets height if aspect ratio is locked
if rpc.width == 0 then
	set_width(64)
end

if rpc.height == 0 then
	set_height(64)
end

local dialog = Dialog{
	title = "Revelnaut's Pixel Converter",
	resizable = true
}


if dialog then

	dialog:separator{
		text = "Sprite"
	}

	dialog:number{
		id = "width",
		label = "Size (pixels)",
		text = tostring(rpc.width),
		hexpand = false,
		onchange = function()
			set_width(dialog.data["width"])
			update_dialog_size_fields(dialog)
			preview(true, function()
				autofit()
			end)
		end
	}

	dialog:number{
		id = "height",
		text = tostring(rpc.height),
		hexpand = false,
		onchange = function()
			set_height(dialog.data["height"])
			update_dialog_size_fields(dialog)
			preview(true, function()
				autofit()
			end)
		end
	}

	dialog:check{
		id = "lock_ratio",
		label = "Lock Ratio",
		selected = rpc.lock_ratio,
		onclick = function()
			rpc.lock_ratio = dialog.data["lock_ratio"]
			if rpc.lock_ratio then
				rpc.height = math.floor(rpc.width / original_aspect_ratio)
			end
			update_dialog_size_fields(dialog)
			preview(false)
		end
	}

	dialog:combobox{
		id = "tiled_mode",
		label = "Tiled Mode",
		option = rpc.tiled_mode,
		options = {
			"none",
			"x",
			"y",
			"both"
		},
		onchange = function()
			rpc.tiled_mode = dialog.data["tiled_mode"]
			preview(true, function()
				autofit()
			end)
		end
	}

	dialog:separator{
		text = "Adjustments"
	}

	dialog:slider {
		id = "brightness",
		label = "Brightness",
		min = -100,
		max = 100,
		value = rpc.brightness,
		onchange = function()
			rpc.brightness = dialog.data["brightness"]
			preview()
		end
	}

	dialog:slider {
		id = "contrast",
		label = "Contrast",
		min = -100,
		max = 100,
		value = rpc.contrast,
		onchange = function()
			rpc.contrast = dialog.data["contrast"]
			preview()
		end
	}

	dialog:separator{}

	dialog:slider {
		id = "hue",
		label = "Hue",
		min = -180,
		max = 180,
		value = rpc.hue,
		onchange = function()
			rpc.hue = dialog.data["hue"]
			preview()
		end
	}

	dialog:slider {
		id = "saturation",
		label = "Saturation",
		min = -100,
		max = 100,
		value = rpc.saturation,
		onchange = function()
			rpc.saturation = dialog.data["saturation"]
			preview()
		end
	}

	dialog:slider {
		id = "value",
		label = "Value",
		min = -100,
		max = 100,
		value = rpc.value,
		onchange = function()
			rpc.value = dialog.data["value"]
			preview()
		end
	}

	dialog:separator{
		text = "Resampling"
	}

	dialog:slider{
		id = "blur_amount",
		label = "Blur",
		min = BLUR_AMOUNT_MIN,
		max = BLUR_AMOUNT_MAX,
		value = rpc.blur_amount,
		onchange = function()
			rpc.blur_amount = dialog.data["blur_amount"]
			preview()
		end
	}

	dialog:slider{
		id = "denoise_amount",
		label = "Denoise",
		min = DENOISE_AMOUNT_MIN,
		max = DENOISE_AMOUNT_MAX,
		value = rpc.denoise_amount,
		onchange = function()
			rpc.denoise_amount = dialog.data["denoise_amount"]
			preview()
		end
	}

	dialog:slider{
		id = "downsampling_quality",
		label = "Downsampling Quality",
		min = DOWNSAMPLE_QUALITY_MIN,
		max = DOWNSAMPLE_QUALITY_MAX,
		value = rpc.downsampling_quality,
		onchange = function()
			rpc.downsampling_quality = dialog.data["downsampling_quality"]
			preview()
		end
	}

	dialog:separator{
		text = "Palette limiting"
	}

	dialog:file{
		id = "palette_path",
		label = "Palette",
		title = "Load Palette",
		open = true,
		filename = app.fs.fileName(rpc.palette_path),
		basepath = app.fs.filePath(rpc.palette_path),
		--entry = true,
		onchange = function()
			rpc.palette_path = dialog.data["palette_path"]
			preview()
		end
	}

	dialog:slider{
		id = "color_limit",
		label = "Color Limit",
		min = 0,
		max = 256,
		value = rpc.color_limit,
		onchange = function()
			rpc.color_limit = dialog.data["color_limit"]
			preview()
		end
	}

	dialog:combobox{
		id = "color_closeness",
		label = "Color Best Fit Criteria",
		option = rpc.color_closeness,
		options = {
			"default",
			"rgb",
			"linearizedRGB",
			"ciexyz",
			"cielab"
		},
		onchange = function()
			rpc.color_closeness = dialog.data["color_closeness"]
			preview()
		end
	}

	dialog:separator{}

	dialog:check{
		id = "preview",
		label = "Preview",
		selected = rpc.preview,
		onclick = function()
			rpc.preview = dialog.data["preview"]
			if rpc.preview then
				preview(false)
			else
				cancel_effect()
			end
			autofit()
		end
	}

	dialog:check{
		id = "fit_on_screen",
		label = "Autofit On Resize",
		selected = rpc.fit_on_screen,
		onclick = function()
			rpc.fit_on_screen = dialog.data["fit_on_screen"]
			--preview(false)
			autofit()
		end
	}

	dialog:slider{
		id = "preview_delay_ms",
		label = "Preview Delay (ms)",
		min = 10,
		max = 1000,
		value = rpc.preview_delay_ms,
		onchange = function()
			rpc.preview_delay_ms = dialog.data["preview_delay_ms"]
		end
	}

	dialog:button{
		focus = true,
		text = "OK",
		onclick = function()
			if effect_applied == false and preview_applied == false then
				apply_effect()
			end
			effect_applied = true
			dialog:close()
		end
	}

	dialog:button{
		text = "Apply",
		onclick = function()
			effect_applied = true
			apply_effect()

			-- Setting this to false stops the effect from being canceled by changing the values
			preview_applied = false
		end
	}

	dialog:button{
		text = "Close"
	}

	-- Don't wait for the delay time for the first generated preview
	preview(false)
	autofit()

	dialog:show{
		hand = true
	}
	
	if effect_applied == false then
		cancel_effect()
	end
	
	set_tiled_mode_view(original_tiled_mode)
	autofit()
else
	apply_effect()
end
