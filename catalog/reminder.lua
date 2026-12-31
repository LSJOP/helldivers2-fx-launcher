-- HD2-Addon: mods/hd2fx/reminder
-- Opt-in break reminder. Count only game updates. No player, file or network access.
local mod = { name = "FX Break Reminder", version = "1.0.0", author = "HD2FX" }
local elapsed, view, previous
local style = { size = 18, color = "#FFFFFF", valign = "middle" }

function mod.on_enable()
    elapsed, previous = 0, 0
end

function mod.on_update(_, dt)
    if not elapsed or type(dt) ~= "number" or not (dt >= 0 and dt < 3600) then return end
    elapsed = elapsed + dt
    local second = math.floor(elapsed)
    if second == previous then return end
    previous = second
    if second < 2700 or second % 2700 >= 10 then
        if view then view.panel:destroy(); view = nil end
        return
    end
    local kit = rawget(_G, "HD2FXHUD")
    if view and view.owner ~= kit then view.panel:destroy(); view = nil end
    if not kit or kit.api ~= 1 then return end
    view = view or kit.open()
    if not view then return end
    local panel, width = kit.frame(view, true)
    if not panel then return end
    local x, y = width - 256, 145
    kit.background(panel, x, y, 216, 34)
    panel:text("Time for a short break", x + 14, y + 17, style)
    panel:finish()
end

function mod.on_disable()
    if view then view.panel:destroy() end
    view, elapsed = nil, nil
end

return mod
