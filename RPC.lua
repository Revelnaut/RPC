-- function print_r (t, fd)
--     -- fd = fd or io.stdout
--     -- local function print(str)
--     --    str = str or ""
--     --    fd:write(str.."\n")
--     -- end
--     local print_r_cache={}
--     local function sub_print_r(t,indent)
--         if (print_r_cache[tostring(t)]) then
--             print(indent.."*"..tostring(t))
--         else
--             print_r_cache[tostring(t)]=true
--             if (type(t)=="table") then
--                 for pos,val in pairs(t) do
--                     if (type(val)=="table") then
--                         print(indent.."["..pos.."] => "..tostring(t).." {")
--                         sub_print_r(val,indent..string.rep(" ",string.len(pos)+8))
--                         print(indent..string.rep(" ",string.len(pos)+6).."}")
--                     elseif (type(val)=="string") then
--                         print(indent.."["..pos..'] => "'..val..'"')
--                     else
--                         print(indent.."["..pos.."] => "..tostring(val))
--                     end
--                 end
--             else
--                 print(indent..tostring(t))
--             end
--         end
--     end
--     if (type(t)=="table") then
--         print(tostring(t).." {")
--         sub_print_r(t,"  ")
--         print("}")
--     else
--         sub_print_r(t,"  ")
--     end
--     print()
-- end

-- print(BlendMode["MULTIPLY"])
-- print("---")
-- print_r(BlendMode)

-- Only execute the script if a sprite is available
if app.sprite == nil then
	app.alert{
		title = "Error: Sprite missing",
		text = "Create or open an image first before using RPC.",
		buttons = "OK"
	}
else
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
			dither_amount = 0,
			dither_blend_mode = BlendMode.OVERLAY,

			preview = true,
			fit_on_screen = true,
			preview_delay_ms = 50
		}
	end

	local DOWNSAMPLING_QUALITY_MIN <const> = 0
	local DOWNSAMPLING_QUALITY_MAX <const> = 6
	local BLUR_AMOUNT_MIN <const> = 0
	local BLUR_AMOUNT_MAX <const> = 6
	local DENOISE_AMOUNT_MIN <const> = 0
	local DENOISE_AMOUNT_MAX <const> = 8
	local DITHER_AMOUNT_MIN <const> = 0
	local DITHER_AMOUNT_MAX <const> = 64

	local BLUR_PASS_WIDTH <const> = 512
	local DEFAULT_WIDTH <const> = 64
	local DEFAULT_HEIGHT <const> = 64

	-- Create short alias for convenience
	local rpc = revelnauts_pixel_converter[app.sprite.id]
	
	local root_path = app.fs.joinPath(app.fs.userConfigPath, "scripts", "RPC")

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
	local value_slider
	local key_by_value

	----------------------------
	-- Define local functions --
	----------------------------

	-- Dithering
	local dither_pattern_image = Image{
		fromFile = app.fs.joinPath(root_path, "dither_matrices", "simple.png")
	}

	function apply_effect()
		cancel_effect()

		local dither_brush = Brush{
			type = BrushType.IMAGE,
			image = dither_pattern_image,
			pattern = BrushPattern.TARGET,
		}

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

					local dither_layer = app.sprite:newLayer()
					dither_layer.blendMode = rpc.dither_blend_mode
					dither_layer.opacity = rpc.dither_amount

					app.useTool{
						tool = "filled_rectangle",
						points = { Point(0, 0), Point(app.sprite.width, app.sprite.height) },
						ink = Ink.SIMPLE,
						brush = dither_brush,
						layer = dither_layer
					}

					app.sprite:flatten()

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
						fitCriteria = rpc.color_closeness,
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

	function value_slider(_dialog, _id, _label, _min, _max)
		_dialog:slider{
			id = _id,
			label = _label,
			min = _min,
			max = _max,
			value = rpc[_id],
			onchange = function()
				rpc[_id] = _dialog.data[_id]
				preview()
			end
		}
	end

	function key_by_value(table, value)
		for k, v in pairs(table) do
			if v == value then
				return k
			end
		end
		return nil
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

		value_slider(dialog, "brightness", "Brightness", -100, 100)
		value_slider(dialog, "contrast", "Contrast", -100, 100)

		dialog:separator{}

		value_slider(dialog, "hue", "Hue", -180, 180)
		value_slider(dialog, "saturation", "Saturation", -100, 100)
		value_slider(dialog, "value", "Value", -100, 100)

		dialog:separator{
			text = "Resampling"
		}

		value_slider(dialog, "blur_amount", "Blur", BLUR_AMOUNT_MIN, BLUR_AMOUNT_MAX)
		value_slider(dialog, "denoise_amount", "Denoise", DENOISE_AMOUNT_MIN, DENOISE_AMOUNT_MAX)
		value_slider(dialog, "downsampling_quality", "Downsampling Quality", DOWNSAMPLING_QUALITY_MIN, DOWNSAMPLING_QUALITY_MAX)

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

		value_slider(dialog, "color_limit", "Color Limit", 0, 256)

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

		value_slider(dialog, "dither_amount", "Dither amount", DITHER_AMOUNT_MIN, DITHER_AMOUNT_MAX)

		local dither_options = {}

		for k,v in pairs(BlendMode) do
			table.insert(dither_options, k)
		end

		dialog:combobox{
			id = "dither_blend_mode",
			label = "Dither Blend Mode",
			option = key_by_value(BlendMode, rpc.dither_blend_mode),
			options = dither_options,
			onchange = function()
				rpc.dither_blend_mode = BlendMode[dialog.data["dither_blend_mode"]]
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

end