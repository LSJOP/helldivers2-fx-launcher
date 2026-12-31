-- HD2-Addon: mods/hd2fx/session
-- Original HD2FX overlay. Time is accumulated from game updates only.
local mod = { name = "FX Session Clock", version = "1.1.0", author = "HD2FX" }
local view, elapsed, previous
local gold = "#FFDA36"
local text = { size = 19, color = "#FFFFFF", valign = "middle", align = "right" }

function mod.on_enable()
    elapsed, previous = 0, -1
end

function mod.on_update(_, dt)
    if not elapsed or type(dt) ~= "number" or not (dt >= 0 and dt < 3600) then return end
    elapsed = elapsed + dt
    local seconds = math.floor(elapsed)
    if seconds == previous then return end
    previous = seconds
    local kit = rawget(_G, "HD2FXHUD")
    if view and view.owner ~= kit then view.panel:destroy(); view = nil end
    if not kit or kit.api ~= 1 then return end
    view = view or kit.open()
    if not view then return end
    local panel, width = kit.frame(view, seconds)
    if not panel then return end
    local x, y = width - 182, 101
    local value = string.format("%02d:%02d:%02d", math.floor(seconds / 3600),
                                math.floor(seconds / 60) % 60, seconds % 60)
    kit.background(panel, x, y, 142, 34)
    panel:circle(x + 22, y + 18, 8, gold, { segments = 20, ring = 1.6 })
    panel:line(x + 22, y + 18, x + 25, y + 13, 2, gold)
    panel:rect(x + 19, y + 5, 6, 2, gold)
    panel:text(value, x + 130, y + 17, text)
    panel:finish()
end

function mod.on_disable()
    if view then view.panel:destroy() end
    view, elapsed = nil, nil
end

return mod
