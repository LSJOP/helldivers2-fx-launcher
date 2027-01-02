-- Optional Lua 5.1 check for explicitly supplied, reviewed, authorized sources.
-- The directory must contain four plain-text files. Never read installed MODs
-- or look up a previous copy in this repository automatically.
local root = assert(arg and arg[1], "Pass the absolute path of an authorized source directory")
assert(root:match("^/") and root ~= "/" and not arg[2], "Expected one absolute source directory")
local function source_file(key)
    local input = assert(io.open(root .. "/" .. key .. ".lua", "rb"))
    local source = input:read(65537)
    input:close()
    assert(source and #source <= 65536 and source:byte(1) ~= 27 and not source:find("%z"),
           "Expected a bounded text-only Lua source")
    return assert(loadstring(source, "@" .. key .. ".lua"))
end

-- Only synthetic panel and player data are exposed to the add-on environment.
local function load_hud(key)
    local frame = { w = 1920, h = 1080 }
    local panel = { draws = 0, clears = 0, destroyed = 0, textRuns = {}, font = true }
    function panel:status() return { font = self.font } end
    local function primitive(_, x, y)
        assert(panel.drawing and x > 0 and x < frame.w and y > 0 and y < frame.h)
    end
    function panel:screen() return frame end
    function panel:begin()
        assert(not self.drawing)
        self.drawing, self.textRuns = true, {}
    end
    function panel:text(s, x, y)
        primitive(self, x, y)
        table.insert(self.textRuns, s)
    end
    panel.rect, panel.line, panel.triangle, panel.circle = primitive, primitive, primitive, primitive
    function panel:finish()
        assert(self.drawing)
        self.drawing, self.draws = false, self.draws + 1
    end
    function panel:clear() self.clears = self.clears + 1 end
    function panel:destroy() self.destroyed = self.destroyed + 1 end
    local globals = { type = type, pcall = pcall, rawget = rawget, rawset = rawset,
                      math = { floor = math.floor, min = math.min }, string = { format = string.format } }
    globals._G = globals
    local code = source_file(key)
    setfenv(code, globals)
    local hud = code()
    hud.on_enable()
    hud.on_update({}, 0.25)
    hud.on_disable()
    assert(panel.draws == 0 and panel.destroyed == 0)
    globals.MDL3 = { gui = { api = 1, canvas = function() return panel end } }
    hud.on_enable()
    local source = source_file("hudkit")
    setfenv(source, globals)
    local kit = source()
    globals.HD2FXHUD = { api = 0 }
    kit.on_enable()
    kit.on_disable()
    assert(globals.HD2FXHUD.api == 0)
    globals.HD2FXHUD = nil
    kit.on_enable()
    return hud, globals, panel, frame, kit
end

local reminder, _, toast = load_hud("reminder")
reminder.on_update({}, 2699)
assert(toast.draws == 0)
reminder.on_update({}, 1)
assert(toast.draws == 1 and toast.textRuns[1] == "Time for a short break")
reminder.on_update({}, 4)
assert(toast.draws == 1)
reminder.on_update({}, 6)
assert(toast.destroyed == 1)
reminder.on_update({}, 2690)
assert(toast.draws == 2)
reminder.on_disable()
assert(toast.destroyed == 2)

local clock, _, face = load_hud("session")
local cold, world, canvas, _, kit = load_hud("session")
canvas.font = false
cold.on_update({}, 0.2)
assert(canvas.draws == 0 and canvas.clears == 0)
canvas.font = true
cold.on_update({}, 1)
assert(canvas.draws == 1)
canvas.font = false
cold.on_update({}, 1)
assert(canvas.clears == 1)
kit.on_disable()
cold.on_update({}, 1)
assert(world.HD2FXHUD == nil and canvas.destroyed == 1)
kit.on_enable()
canvas.font = true
cold.on_update({}, 1)
assert(canvas.draws == 2)
cold.on_disable()
kit.on_disable()
assert(canvas.destroyed == 2 and world.HD2FXHUD == nil)
for i = 1, 7 do clock.on_update({}, 0.125) end
assert(face.draws == 1 and face.textRuns[1] == "00:00:00")
clock.on_update({}, 0.125)
assert(face.draws == 2 and face.textRuns[1] == "00:00:01")
clock.on_update({}, -10)
clock.on_update({}, 0/0)
clock.on_update({}, 3599.5)
assert(face.draws == 3 and face.textRuns[1] == "01:00:00")
clock.on_disable()
clock.on_enable()
clock.on_update({}, 0.1)
assert(face.textRuns[1] == "00:00:00" and face.destroyed == 1)
clock.on_disable()
clock.on_update({}, 1)
assert(face.destroyed == 2 and face.draws == 4)

local mod, env, panel, frame = load_hud("supplies")
local data, calls, ready = nil, 0, false
local function draw()
    mod.on_update({}, 0.25)
    return table.concat(panel.textRuns, " ")
end
draw()
env.HD2Data = {
    ready = function() return ready end,
    player_ammo = function(...)
        assert(select("#", ...) == 0)
        calls = calls + 1
        return data
    end
}
draw()
assert(calls == 0)
ready = true
draw()
assert(calls == 1 and panel.draws == 0)
data = { weapon = { rounds = 7, capacity = 30 }, stims = 3, stims_max = 4, grenades = 2, grenades_max = 6 }
assert(draw() == "7/30 3/4 2/6")
for i = 1, 32 do mod.on_update({}, 1/32) end
assert(calls == 6 and panel.draws == 1)
frame.w = 2560
draw()
assert(panel.draws == 2)
data.weapon = { ammo_type = "heat", heat = { value = 30, max = 50 } }
assert(draw() == "60% 3/4 2/6")
data.weapon.heat.max = 0
data.stims = nil
assert(draw() == "- - 2/6")
data = nil
draw()
draw()
assert(panel.clears == 1)
data = { grenades = 0 }
assert(draw() == "- - 0")
env.HD2Data = nil
draw()
assert(panel.clears == 2)
mod.on_disable()
draw()
assert(panel.destroyed == 1 and panel.draws == 5)
print("PASS authorized HUD sources, synthesized local data, redraw limits, reset and cleanup")
