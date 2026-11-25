if revelnauts_pixel_converter == nil then
    revelnauts_pixel_converter = {
        pixels_per_meter = 100,
        width_meters = 2,
        height_meters = 2,
        
        despeckle_scale = 3,
        despeckle_amount = 3,
        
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

            if rpc.despeckle_amount > 0 then
                app.command.SpriteSize{
                    ui = false,
                    width = rpc.despeckle_scale * rpc.pixels_per_meter * rpc.width_meters,
                    height = rpc.despeckle_scale * rpc.pixels_per_meter * rpc.height_meters,
                    method = "bilinear"
                }

                app.command.Despeckle{
                    ui = false,
                    width = rpc.despeckle_amount,
                    height = rpc.despeckle_amount,
                    tiledMode = "both"
                }
            end

            app.command.SpriteSize{
                ui = false,
                width = rpc.pixels_per_meter * rpc.width_meters,
                height = rpc.pixels_per_meter * rpc.height_meters,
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
        id = "pixels_per_meter",
        label = "Pixels per meter",
        text = tostring(rpc.pixels_per_meter),
        onchange = function()
            rpc.pixels_per_meter = dialog.data["pixels_per_meter"]
            instant_preview()
        end
    }

    dialog:number{
        id = "width_meters",
        label = "Size (meters)",
        text = tostring(rpc.width_meters),
        hexpand = false,
        onchange = function()
            rpc.width_meters = dialog.data["width_meters"]
            instant_preview()
        end
    }

    dialog:number{
        id = "height_meters",
        --label = "Height (meters)",
        text = tostring(rpc.width_meters),
        hexpand = false,
        onchange = function()
            rpc.height_meters = dialog.data["height_meters"]
            instant_preview()
        end
    }

    dialog:slider{
        id = "despeckle_scale",
        label = "Despeckle scale",
        min = 1,
        max = 6,
        value = rpc.despeckle_scale,
        onchange = function()
            rpc.despeckle_scale = dialog.data["despeckle_scale"]
            instant_preview()
        end
    }

    dialog:slider{
        id = "despeckle_amount",
        label = "Despeckle amount",
        min = 0,
        max = 8,
        value = rpc.despeckle_amount,
        onchange = function()
            rpc.despeckle_amount = dialog.data["despeckle_amount"]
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
