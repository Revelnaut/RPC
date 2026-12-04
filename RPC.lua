function init(plugin)
	plugin:newCommand{
		id = "Convert",
		title = "Convert to Pixel Art",
		group = "edit_fx",
		onclick = function()
			convert()
		end
	}
end

function convert()
	-- Only execute the script if a sprite is available
	if app.sprite == nil then
		app.alert{
			title = "Error: Sprite missing",
			text = "Create or open an image first before using RPC.",
			buttons = "OK"
		}
	elseif app.apiVersion < 38 then
		app.alert{
			title = "API version out of date",
			text = "RPC requires Aseprite version 1.3.16 or above. Update Aseprite to the latest version to use the plugin.",
			buttons = "OK"
		}
	else
		-- Define the global revelnauts_pixel_converter container variable where the plugin state is retained while Aseprite is open
		if revelnauts_pixel_converter == nil then
			revelnauts_pixel_converter = {}
		end

		if revelnauts_pixel_converter["global"] == nil then
			revelnauts_pixel_converter["global"] = {
				dialog_bounds = nil,
				dithering_matrix_names = nil,
				dithering_matrix_images = nil
			}
		end

		-- The container is an array that is indexed using the currently open sprite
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

				blur_amount = 0,
				denoise_amount = 2,
				softness = 3,
				
				color_limit = 0,
				color_closeness = "default",
				dithering_pattern = "simple",
				dithering_amount = 0,
				dithering_mode = "medium",

				preview = true,
				fit_on_screen = true,
				preview_delay_ms = 150
			}
		end

		local BLUR_AMOUNT_MIN <const> = 0
		local BLUR_AMOUNT_MAX <const> = 6
		local DENOISE_AMOUNT_MIN <const> = 0
		local DENOISE_AMOUNT_MAX <const> = 8
		local SOFTNESS_MIN <const> = 0
		local SOFTNESS_MAX <const> = 3

		local DITHERING_AMOUNT_MIN <const> = 0
		local DITHERING_AMOUNT_MAX <const> = 64

		local BLUR_PASS_WIDTH <const> = 512
		local DEFAULT_WIDTH <const> = 64
		local DEFAULT_HEIGHT <const> = 64

		-- Create short alias for convenience
		local rpc = revelnauts_pixel_converter[app.sprite.id]
		local rpc_g = revelnauts_pixel_converter["global"]
		
		local root_path = app.fs.joinPath(app.fs.userConfigPath, "extensions", "RPC")

		-- Load dithering matrix images into a global table that's persistent across sprites
		if rpc_g.dithering_matrices == nil then
			rpc_g.dithering_matrices = {}
			rpc_g.dithering_matrix_names = {}

			local dithering_matrices_path = app.fs.joinPath(root_path, "dithering_matrices")
			local dithering_matrix_files = app.fs.listFiles(dithering_matrices_path)

			for k, v in ipairs(dithering_matrix_files) do
				local name = app.fs.fileTitle(v)
				table.insert(rpc_g.dithering_matrix_names, name)
				rpc_g.dithering_matrices[name] = Image{
					fromFile = app.fs.joinPath(dithering_matrices_path, v)
				}
			end
		end

		-- Track if the effect has been applied.
		-- Used to check if we need to undo changes in instant preview mode.
		local preview_applied = false

		-- Use a Timer to delay applying the effect for preview so the dialog runs smoothly.
		local preview_timer = nil

		local original_width = app.sprite.width
		local original_height = app.sprite.height
		local original_aspect_ratio = original_width / original_height

		local keep_dialog_in_window_bounds = true

		-----------------------------
		-- Declare local functions --
		-----------------------------

		local apply_effect
		local preview
		local undo_preview
		local update_dialog_size_fields
		local set_width
		local set_height
		local blur_image
		local add_color_before_index
		local fit_on_screen
		local value_slider
		local set_tiled_mode
		local current_tiled_mode
		local number_to_tiled_mode

		----------------------------
		-- Define local functions --
		----------------------------
		
		function apply_effect()
			local dithering_brush = Brush{
				type = BrushType.IMAGE,
				image = rpc_g.dithering_matrices[rpc.dithering_pattern],
				pattern = BrushPattern.TARGET,
			}

			app.transaction(
				function()
					app.sprite:flatten()

					-- Grab the currently active palette. This will be used for color limiting-
					local palette = Palette(app.sprite.palettes[1])

					app.command.ChangePixelFormat {
						ui = false,
						format = "rgb"
					}

					set_tiled_mode(rpc.tiled_mode)
					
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

					-- Downsampling is repeated depending on the softness and width parameters. Example:
					-- Softness is 3 and chosen width is 100, the image will be resized as follows:
					-- width -> 400
					-- width -> 200
					-- width -> 100

					-- Downsampling pass
					if rpc.softness > 0 then
						local iteration = 0
						while iteration < rpc.softness do
							local power = rpc.softness - (iteration + 1)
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
					else -- If softness is 0, do a simple nearest-neighbour resize
						app.command.SpriteSize{
							ui = false,
							width = rpc.width,
							height = rpc.height,
							method = "nearest"
						}
					end

					-- Adjustment pass
					app.command.BrightnessContrast {
						ui = false,
						brightness = rpc.brightness,
						contrast = rpc.contrast
					}

					app.command.HueSaturation {
						ui = false,
						mode = "hsv",
						hue = rpc.hue,
						saturation = rpc.saturation
					}

					-- Dithering pass
					app.command.DuplicateLayer()
					local dithering_layer = app.sprite.layers[#app.sprite.layers]
					if rpc.dithering_mode == "bright" then
						dithering_layer.blendMode = BlendMode.ADDITION
					elseif rpc.dithering_mode == "dark" then
						dithering_layer.blendMode = BlendMode.SUBTRACT
					else
						dithering_layer.blendMode = BlendMode.OVERLAY
					end
					dithering_layer.opacity = rpc.dithering_amount

					app.useTool{
						tool = "filled_rectangle",
						points = { Point(0, 0), Point(app.sprite.width, app.sprite.height) },
						ink = Ink.LOCK_ALPHA,
						brush = dithering_brush,
						layer = dithering_layer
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

					app.sprite:setPalette(palette)
					
					-- Add a transparecy entry as the first color in the palette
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

					app.sprite:setPalette(palette)
				end
			)
		end

		function preview(wait, oncompletion)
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
							undo_preview()
							apply_effect()
							preview_applied = true
							preview_timer:stop()
							if oncompletion then
								oncompletion()
							end
						end
					}
					preview_timer:start()
				else
					undo_preview()
					apply_effect()
					preview_applied = true
				end
			end
		end

		function undo_preview()
			-- Undo previous effect if it has already been applied
			if preview_applied == true then
				app.command.Undo()
			end
			preview_applied = false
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

		function fit_on_screen()
			if rpc.fit_on_screen then
				app.command.FitScreen()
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

		function set_tiled_mode(mode)
			if mode ~= current_tiled_mode() then
				app.command.TiledMode{
					axis = mode
				}
			end
		end

		function number_to_tiled_mode(number)
			if number == 1 then return "x" end
			if number == 2 then return "y" end
			if number == 3 then return "both" end
			return "none"
		end

		function current_tiled_mode()
			return number_to_tiled_mode(app.preferences.document(app.sprite).tiled.mode)
		end

		------------------------
		-- Begin main script  --
		------------------------

		-- Fetch the original tiled mode so we can change back to it once the script is done
		local original_tiled_mode = current_tiled_mode()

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
						fit_on_screen()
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
						fit_on_screen()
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
						fit_on_screen()
					end)
				end
			}

			dialog:separator{
				text = "Adjustments"
			}

			value_slider(dialog, "brightness", "Brightness", -100, 100)
			value_slider(dialog, "contrast", "Contrast", -100, 100)
			value_slider(dialog, "hue", "Hue", -180, 180)
			value_slider(dialog, "saturation", "Saturation", -100, 100)

			dialog:separator{
				text = "Resampling"
			}

			value_slider(dialog, "blur_amount", "Blur", BLUR_AMOUNT_MIN, BLUR_AMOUNT_MAX)
			value_slider(dialog, "denoise_amount", "Denoise", DENOISE_AMOUNT_MIN, DENOISE_AMOUNT_MAX)
			value_slider(dialog, "softness", "Softness", SOFTNESS_MIN, SOFTNESS_MAX)

			dialog:separator{
				text = "Palette limiting"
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

			dialog:separator{
				text = "Dithering"
			}

			dialog:combobox{
				id = "dithering_pattern",
				label = "Dithering Pattern",
				option = rpc.dithering_pattern,
				options = rpc_g.dithering_matrix_names,
				onchange = function()
					rpc.dithering_pattern = dialog.data["dithering_pattern"]
					preview()
				end
			}

			value_slider(dialog, "dithering_amount", "Dithering Amount", DITHERING_AMOUNT_MIN, DITHERING_AMOUNT_MAX)

			dialog:combobox{
				id = "dithering_mode",
				label = "Dithering Mode",
				option = rpc.dithering_mode,
				options = {
					"bright",
					"medium",
					"dark"
				},
				onchange = function()
					rpc.dithering_mode = dialog.data["dithering_mode"]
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
						undo_preview()
					end
					fit_on_screen()
				end
			}

			dialog:check{
				id = "fit_on_screen",
				label = "Fit On Screen",
				selected = rpc.fit_on_screen,
				onclick = function()
					rpc.fit_on_screen = dialog.data["fit_on_screen"]
					fit_on_screen()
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
					apply_effect()
					fit_on_screen()
					dialog:close()
				end
			}

			dialog:button{
				text = "Apply",
				onclick = function()
					apply_effect()
					fit_on_screen()
				end
			}

			dialog:button{
				text = "Close"
			}

			-- Set wait-argument to false so the first preview is instant
			preview(false)
			fit_on_screen()

			-- Use globally saved position and size for the dialog, if it has been previously open
			if rpc_g.bounds ~= nil then
				-- Make sure the saved bounds are not outside the window area
				if keep_dialog_in_window_bounds then
					rpc_g.bounds.x = math.max(rpc_g.bounds.x, 50 - rpc_g.bounds.width)
					rpc_g.bounds.y = math.max(rpc_g.bounds.y, 50 - rpc_g.bounds.height)
					rpc_g.bounds.x = math.min(rpc_g.bounds.x, app.window.width - 50)
					rpc_g.bounds.y = math.min(rpc_g.bounds.y, app.window.height - 50)
				end
				dialog.bounds = rpc_g.bounds
			end

			dialog:show{
				hand = true
			}

			-- Save dialog bounds
			rpc_g.bounds = dialog.bounds
			
			undo_preview()
			
			set_tiled_mode(original_tiled_mode)
			fit_on_screen()
		else
			apply_effect()
		end
	end
end