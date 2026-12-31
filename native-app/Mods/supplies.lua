-- HD2-Addon: mods/hd2fx/supplies
-- Original HD2FX overlay. Read only the local player's own counters.
local mod = { name = "FX Supply HUD", version = "1.0.0", author = "HD2FX" }
local panel, wait, last, width, height
local white = { size = 19, color = "#FFFFFF", valign = "middle" }
local gold = "#FFDA36"

local function samples()
    local hub = rawget(_G, "HD2Data")
    if not hub or not hub.ready() then return end
    local me = hub.player_ammo()
    if type(me) ~= "table" then return end
    return me
end

local function valid(n)
    return type(n) == "number" and n >= 0 and n < 100000
end

local function count(n, maximum)
    if not valid(n) then return "-" end
    if valid(maximum) and maximum > 0 then
        return string.format("%d/%d", n, maximum)
    end
    return string.format("%d", n)
end

local function ammo(weapon)
    if type(weapon) ~= "table" then return "-" end
    if weapon.ammo_type ~= "heat" then return count(weapon.rounds, weapon.capacity) end
    local h = weapon.heat
    if type(h) ~= "table" or not valid(h.value) or not valid(h.max) or h.max == 0 then return "-" end
    return string.format("%.0f%%", 100 * math.min(h.value / h.max, 1))
end

function mod.on_enable()
    local api = rawget(_G, "MDL3") or rawget(_G, "MDL")
    if api and api.gui and (api.gui.api or 0) >= 1 then
        panel = api.gui.canvas({ layer = 34 })
    end
    wait, last, width, height = 0, nil, nil, nil
end

function mod.on_update(_, dt)
    if not panel or type(dt) ~= "number" or not (dt >= 0 and dt < 3600) then return end
    wait = wait - dt
    if wait > 0 then return end
    wait = 0.25
    local ok, me = pcall(samples)
    if not ok or not me then
        if last then panel:clear() end
        last = nil
        return
    end
    local rounds = ammo(me.weapon)
    local stims, grenades = count(me.stims, me.stims_max), count(me.grenades, me.grenades_max)
    local key = rounds .. "|" .. stims .. "|" .. grenades
    local screen = panel:screen()
    if key == last and screen.w == width and screen.h == height then return end
    last, width, height = key, screen.w, screen.h
    local x, y = math.floor(width / 2) - 159, screen.h - 99
    panel:begin()
    panel:rect(x, y, 318, 36, "#080C14BF")
    panel:rect(x, y, 3, 36, gold)
    -- Cartridge, medical cross and grenade. No fonts or artwork from the game.
    panel:rect(x + 17, y + 12, 8, 13, gold)
    panel:triangle(x + 17, y + 11, x + 21, y + 6, x + 25, y + 11, gold)
    panel:rect(x + 16, y + 26, 10, 2, gold)
    panel:text(rounds, x + 34, y + 18, white)
    panel:rect(x + 142, y + 10, 5, 16, "#89EFC7")
    panel:rect(x + 137, y + 15, 15, 5, "#89EFC7")
    panel:text(stims, x + 161, y + 18, white)
    panel:circle(x + 242, y + 20, 7, gold)
    panel:rect(x + 239, y + 9, 6, 4, gold)
    panel:line(x + 243, y + 9, x + 250, y + 12, 2, gold)
    panel:text(grenades, x + 256, y + 18, white)
    panel:finish()
end

function mod.on_disable()
    if panel then panel:destroy() end
    panel, last = nil, nil
end

return mod
