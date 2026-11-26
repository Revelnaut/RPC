-- Define the global revelnauts_pixel_converter container variable where the plugin state is retained while Aseprite is open
if revelnauts_pixel_converter == nil then
	revelnauts_pixel_converter = {
		width = 200,
		height = 200,
		tiled_mode = "both",

		hue = 0,
		saturation = 0,
		value = 0,

		denoise_upscale = 2,
		denoise_amount = 3,
		
		palette_path = app.fs.joinPath(app.fs.userConfigPath, "palettes", "default.ase"),
		color_limit = 0,
		color_closeness = "cielab",

		preview = true,
		preview_delay_ms = 300
	}
end

-- Create short alias for convenience
local rpc = revelnauts_pixel_converter

-- Track if the effect has been applied.
-- Used to check if we need to undo changes in instant preview mode.
local effect_applied = false

-- Tracks if OK has been pressed and we want to keep the changes.
local effect_accepted = false

-- Use a Timer to delay applying the effect for preview so the dialog runs smoothly
local preview_timer = nil

local original_width = app.sprite.width
local original_height = app.sprite.height
local original_tiled_mode = app.preferences.document(app.sprite).tiled.mode

-----------------------------
-- Declare local functions --
-----------------------------

local validate_parameters
local preview
local apply_effect
local cancel_effect

----------------------------
-- Define local functions --
----------------------------

function apply_effect()
	cancel_effect()

	if validate_parameters() then
		app.transaction(
			function()
				-- Check if sprite is already smaller than the resulting sprite would be and omit initial resize and despeckle steps

				app.command.ChangePixelFormat {
					ui = false,
					format = "rgb"
				}

				app.command.HueSaturation {
					ui = false,
					mode = "hsv",
					hue = rpc.hue,
					saturation = rpc.saturation,
					value = rpc.value
				}

				app.command.TiledMode{
					axis = rpc.tiled_mode
				}

				if rpc.denoise_amount > 0 then
					app.command.SpriteSize{
						ui = false,
						width = rpc.denoise_upscale * rpc.width,
						height = rpc.denoise_upscale * rpc.height,
						method = "bilinear"
					}

					app.command.Despeckle{
						ui = false,
						width = rpc.denoise_amount,
						height = rpc.denoise_amount,
						tiledMode = rpc.tiled_mode
					}
				end

				-- Only need to do another resize if using upscaling
				if rpc.denoise_upscale > 1 then
					app.command.SpriteSize{
						ui = false,
						width = rpc.width,
						height = rpc.height,
						method = "bilinear"
					}
				end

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

				effect_applied = true

				app.command.FitScreen()
			end
		)
	end
end

function cancel_effect()
	-- Undo previous effect if it has already been applied
	if effect_applied == true then
		app.command.Undo()
		app.command.TiledMode{
			axis = original_tiled_mode
		}
	end
	effect_applied = false
	app.command.FitScreen()
end

function validate_parameters()
	if Palette{fromFile = rpc.palette_path} == nil then
		return false
	end
	return true
end

function preview(wait)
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
				end
			}
			preview_timer:start()
		else
			apply_effect()
		end
	end
end

--------------------
-- Create dialog  --
--------------------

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
		label = "Size",
		text = tostring(rpc.width),
		hexpand = false,
		onchange = function()
			rpc.width = dialog.data["width"]
			preview()
		end
	}

	dialog:number{
		id = "height",
		text = tostring(rpc.height),
		hexpand = false,
		onchange = function()
			rpc.height = dialog.data["height"]
			preview()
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
			preview()
		end
	}

	dialog:separator{
		text = "HSV"
	}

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
		text = "Denoising"
	}

	dialog:slider{
		id = "denoise_upscale",
		label = "Denoise Upscaling",
		min = 1,
		max = 3,
		value = rpc.denoise_upscale,
		onchange = function()
			rpc.denoise_upscale = dialog.data["denoise_upscale"]
			preview()
		end
	}

	dialog:slider{
		id = "denoise_amount",
		label = "Denoise Amount",
		min = 1,
		max = 8,
		value = rpc.denoise_amount,
		onchange = function()
			rpc.denoise_amount = dialog.data["denoise_amount"]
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
			"euclidean",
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
			effect_accepted = true
			apply_effect()
			dialog:close()
		end
	}

	dialog:button{
		text = "Apply",
		onclick = function()
			apply_effect()

			-- Setting this to false stops the effect from being canceled by changing the values
			effect_applied = false
		end
	}

	dialog:button{
		text = "Close"
	}

	-- Don't wait for the delay time for the first generated preview
	preview(false)

	dialog:show{}
	
	if effect_accepted == false then
		cancel_effect()
	end
else
	apply_effect()
end
