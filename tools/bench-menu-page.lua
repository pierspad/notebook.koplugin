-- Offscreen CPU benchmark. Run with KOReader's LuaJIT from its runtime
-- directory. Only blitbuffer is native. The UI stubs omit glyph drawing,
-- system input and panel refresh. Times below are not pen-to-panel latency.
require("setupkoenv")
local BB = require("ffi/blitbuffer")
local dir = assert(arg[1], "pass the plugin Lua directory")
local spec = arg[2] or dir .. "/spec"
dofile(spec .. "/support.lua").installStubs()
dofile(spec .. "/uistubs.lua").install({})
package.loaded["ffi/blitbuffer"] = BB
local Screen = require("device").screen
local UI = require("ui/uimanager")
Screen.getWidth = function() return 1860 end
Screen.getHeight = function() return 2480 end
Screen.scaleBySize = function(_, v) return math.floor(v * 3 + 0.5) end
G_reader_settings = {readSetting=function() end, saveSetting=function() end}
local loadPlugin = dofile(dir .. "/loader.lua")(dir)
local book = loadPlugin("notebook"):new{document=loadPlugin("document"):new(nil)}
local Stroke = loadPlugin("stroke")
local menu
UI.show = function(_, w) menu = w end
Screen.bb = BB.new(1860, 2480, BB.TYPE_BB8)
book:paintTo(Screen.bb, 0, 0)

local function add(i)
    local s = Stroke:new{tool="pen", width=4}
    local x, y = 40 + (i % 40) * 43, 200 + math.floor(i / 40) % 44 * 48
    for j=0,30 do s:addPoint(x+j, y+10*math.sin(j*0.36), 1) end
    book.document:addStroke(s)
end

local function run(name, n, fn)
    local timings = {}
    for i=1,n do
        local start = os.clock()
        fn(i)
        timings[i] = (os.clock() - start) * 1000
        assert(not loadPlugin("safe").failed, name)
    end
    table.sort(timings)
    print(string.format("%s n=%d median=%.3fms p95=%.3fms", name, n,
        timings[math.ceil(n/2)], timings[math.ceil(n*0.95)]))
end

local function paint() book.canvas:paintTo(Screen.bb, 0, book.canvas.content.y) end
for i=1,1600 do add(i) end
run("cold", 10, function()
    for _,entry in ipairs(book.canvas.page_render_cache or {}) do entry.bb:free() end
    book.canvas.page_render_cache = nil
    paint()
end)
run("unchanged", 20, paint)
run("append", 15, function(i) add(i+1600); paint() end)
UI.getTopmostVisibleWidget = function() return menu end
UI.setDirty = function() end
local function open() book:_openToolOptions(1); menu:paintTo(Screen.bb, 0, 0) end
open()
run("repaint", 50, function() menu:paintTo(Screen.bb, 0, 0) end)
run("close+open", 100, function() menu:onCloseWidget(); open() end)
run("colors", 100, function(i) menu.action_rows[8+i%2].row:onTap() end)
run("width", 100, function(i) menu.footer.choices[3+i%2]:onTap() end)
menu:onCloseWidget()
book.canvas:stop()
Screen.bb:free()
