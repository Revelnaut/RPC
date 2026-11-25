if revelnauts_pixel_converter == nil then
    revelnauts_pixel_converter = {
        width = 200,
        height = 200,
        
        denoise_upscale = 2,
        denoise_amount = 2,
        
        color_closeness = "rgb",

        instant_preview = true
    }
end

local rpc = revelnauts_pixel_converter
local effect_applied = false
local effect_accepted = false

local dialog = Dialog{
    title = "Revelnaut's Pixelizer",
    resizable = true
}

local function cancel_effect()
    -- Undo previous effect if it has already been applied
    if effect_applied == true then
        app.command.Undo()
    end
    effect_applied = false
end

local function apply_effect()
    cancel_effect()

    app.transaction(
        function()
            -- Check if sprite is already smaller than the resulting sprite would be and omit initial resize and despeckle steps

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
                    tiledMode = "both"
                }
            end

            app.command.SpriteSize{
                ui = false,
                width = rpc.width,
                height = rpc.height,
                method = "bilinear"
            }

            app.command.LoadPalette{
                ui = false,
                preset = "pixelizer_duel"
            }

            app.command.ChangePixelFormat{
                ui = false,
                format = "indexed",
                rgbmap = "octree",
                fitCriteria = rpc.color_closeness
            }

            effect_applied = true
        end
    )
end

local function instant_preview()
    if rpc.instant_preview == true then
        apply_effect()
    end
end

if dialog then

    dialog:number{
        id = "width",
        label = "Size",
        text = tostring(rpc.width),
        hexpand = false,
        onchange = function()
            rpc.width = dialog.data["width"]
            instant_preview()
        end
    }

    dialog:number{
        id = "height",
        --label = "Height (meters)",
        text = tostring(rpc.height),
        hexpand = false,
        onchange = function()
            rpc.height = dialog.data["height"]
            instant_preview()
        end
    }

    dialog:slider{
        id = "denoise_upscale",
        label = "Denoise upscaling",
        min = 1,
        max = 3,
        value = rpc.denoise_upscale,
        onchange = function()
            rpc.denoise_upscale = dialog.data["denoise_upscale"]
            instant_preview()
        end
    }

    dialog:slider{
        id = "denoise_amount",
        label = "Denoise amount",
        min = 1,
        max = 8,
        value = rpc.denoise_amount,
        onchange = function()
            rpc.denoise_amount = dialog.data["denoise_amount"]
            instant_preview()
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
            instant_preview()
        end
    }

    dialog:check{
        id = "instant_preview",
        label = "Preview",
        selected = rpc.instant_preview,
        onclick = function()
            rpc.instant_preview = dialog.data["instant_preview"]
            instant_preview()

            if rpc.instant_preview == false then
                cancel_effect()
            end
        end
    }

    dialog:button{
        text = "OK",
        onclick = function()
            effect_accepted = true
            apply_effect()
            dialog:close()
        end
    }

    dialog:button{
        focus = true,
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

    instant_preview()

    dialog:show{
        hand = true
    }
    
    if effect_accepted == false then
        cancel_effect()
    end
else
    apply_effect()
end
