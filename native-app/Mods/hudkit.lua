-- HD2-Addon: mods/hd2fx/hudkit
-- Shared drawing support for the HD2FX add-ons. No update loop or player data.
local kit = { name = "FX HUD Kit", version = "1.0.0", author = "HD2FX", api = 1 }

function kit.on_enable()
    if rawget(_G, "HD2FXHUD") == nil then rawset(_G, "HD2FXHUD", kit) end
end

function kit.on_disable()
    if rawget(_G, "HD2FXHUD") == kit then rawset(_G, "HD2FXHUD", nil) end
end

-- The calling add-on owns its canvas. Never keep a list of game objects here.
function kit.open()
    local api = rawget(_G, "MDL3") or rawget(_G, "MDL")
    if not api or not api.gui or (api.gui.api or 0) < 1 then return end
    return { panel = api.gui.canvas({ layer = 34 }), owner = kit }
end

function kit.hide(view)
    if view.key ~= nil then
        view.panel:clear()
        view.key = nil
    end
end

-- Don't draw empty boxes while MDL3 prepares its native text service.
function kit.frame(view, key)
    local panel = view.panel
    if rawget(_G, "HD2FXHUD") ~= kit or panel:status().font == false then
        kit.hide(view)
        return
    end
    local screen = panel:screen()
    if key == view.key and screen.w == view.w and screen.h == view.h then return end
    view.key, view.w, view.h = key, screen.w, screen.h
    panel:begin()
    return panel, screen.w, screen.h
end

function kit.background(panel, x, y, w, h)
    panel:rect(x, y, w, h, "#080C14BF")
    panel:rect(x, y, 3, h, "#FFDA36")
end

return kit
