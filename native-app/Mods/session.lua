-- HD2-Addon: mods/hd2fx/session
-- Original HD2FX overlay. Time is accumulated from game updates only.
local mod = { name = "FX Session Clock", version = "1.0.0", author = "HD2FX" }
local panel, elapsed, previous
local gold = "#FFDA36"
local text = { size = 19, color = "#FFFFFF", valign = "middle", align = "right" }

function mod.on_enable()
    elapsed, previous = 0, -1
    local api = rawget(_G, "MDL3") or rawget(_G, "MDL")
    if api and api.gui and (api.gui.api or 0) >= 1 then
        panel = api.gui.canvas({ layer = 34 })
    end
end

function mod.on_update(_, dt)
    if not panel or type(dt) ~= "number" or not (dt >= 0 and dt < 3600) then return end
    elapsed = elapsed + dt
    local seconds = math.floor(elapsed)
    if seconds == previous then return end
    previous = seconds
    local width = panel:screen().w
    local x, y = width - 182, 101
    local value = string.format("%02d:%02d:%02d", math.floor(seconds / 3600),
                                math.floor(seconds / 60) % 60, seconds % 60)
    panel:begin()
    panel:rect(x, y, 142, 34, "#080C14B8")
    panel:rect(x, y, 3, 34, gold)
    panel:circle(x + 22, y + 18, 8, gold, { segments = 20, ring = 1.6 })
    panel:line(x + 22, y + 18, x + 25, y + 13, 2, gold)
    panel:rect(x + 19, y + 5, 6, 2, gold)
    panel:text(value, x + 130, y + 17, text)
    panel:finish()
end

function mod.on_disable()
    if panel then panel:destroy() end
    panel = nil
end

return mod
