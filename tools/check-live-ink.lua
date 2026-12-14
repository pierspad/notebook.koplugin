-- Real BB8/RGB32 integration; run from KOReader with /plugin/lua as argument.
require('setupkoenv')
G_defaults=require('luadefaults'):open()
G_reader_settings=require('luasettings'):open('/tmp/live-ink-settings.lua')
local Device=require('device');require('document/canvascontext'):init(Device)
local load=dofile(arg[1]..'/loader.lua')(arg[1])
local BB=require('ffi/blitbuffer');local Screen=Device.screen
local Canvas,Document,Stroke=load('canvas'),load('document'),load('stroke')
local ui,fast=0,0
Screen.refreshUI=function() ui=ui+1 end
Screen.refreshFast=function() fast=fast+1 end
Screen.refreshFull=function() error('unexpected full refresh') end
-- Independent palette oracle: comparing live and full rendering alone could
-- let both paths paint the same wrong (black) color.
for _,rgb in ipairs({false,true}) do
 for _,tint in ipairs({0x1E53935,0x11E88E5,0x1FDD835,0x143A047,0x18E24AA}) do
  for _,count in ipairs({1,2}) do
    local bb=BB.new(64,64,rgb and BB.TYPE_BBRGB32 or BB.TYPE_BB8)
    bb:paintRect(0,0,64,64,BB.COLOR_WHITE)
    local stroke=Stroke:new{tool='highlighter',width=12,color=0,tint=tint}
    stroke:addPoint(20,30,1)
    if count==2 then stroke:addPoint(44,30,1) end
    load('renderer').drawStroke(bb,stroke,nil,rgb)
    local pixel=bb:getPixel(20,30)
    local r=math.floor(tint/65536)%256
    local g=math.floor(tint/256)%256
    local b=tint%256
    if not rgb then r=math.floor((4898*r+9618*g+1869*b)/16384+0.5);g=r;b=r end
    assert(pixel:getR()==r and pixel:getG()==g and pixel:getB()==b,'marker palette lost selected color')
    if rgb then assert(pixel:getAlpha()==255,'marker framebuffer pixel became transparent') end
    bb:free()
  end
 end
end
local original=Screen.bb
local w,h=Screen:getWidth(),Screen:getHeight()
for _,rgb in ipairs({false,true}) do
 Screen.isColorEnabled=function() return rgb end
 for _,zoom in ipairs({1,2}) do
  for _,style in ipairs({'fineliner','fountain','pencil','highlighter'}) do
    Screen.bb=BB.new(w,h,rgb and BB.TYPE_BBRGB32 or BB.TYPE_BB8)
    local doc=Document:new('/tmp/live-ink-native.scribe');doc:setTemplate('blank')
    local c=Canvas:new{document=doc,content={x=0,y=0,w=w,h=h}}
    c.pen_style=style;c.pen_color=0x1E53935;c.pen_width=7;c.highlighter_width=24
    c.highlighter_color=0x1FDD835
    local text=Stroke:new{tool='pen',width=3,color=0}
    text:addPoint(10,160,1);text:addPoint(w-20,160,1);doc:addStroke(text)
    c:setZoom(zoom);if zoom==2 then c.zoom_x=23;c.zoom_y=31 end
    c:paintTo(Screen.bb,0,0)
    local tool=style=='highlighter' and style or 'pen'
    local n=ui
    if zoom==1 then c:_beginStroke(tool,100,140,1);c:_extendStroke(230,185,1)
    else c:_zoomStylus({id=1,x=100,y=140,pressure=4095},tool)
        c:_zoomStylus({id=1,x=230,y=185,pressure=4095},tool) end
    assert(c.live_ink,'preview not started')
    if arg[2] and style=='highlighter' then
        Screen.bb:writePNG(arg[2]..'/marker-preview-'..zoom..'-'..tostring(rgb)..'.png')
    end
    if zoom==1 then c:_endStroke() else c:_zoomStylus({id=-1},tool) end
    assert(not c.live_ink and ui==n,'preview leaked or gray update queued')
    local actual=Screen.bb:copy();c:paintTo(Screen.bb,0,0)
    for y=0,h-1 do for x=0,w-1 do
        local a,b=actual:getPixel(x,y),Screen.bb:getPixel(x,y)
        assert(a:getR()==b:getR() and a:getG()==b:getG() and a:getB()==b:getB(),
            string.format('residue %s zoom=%d RGB=%s at %d,%d',style,zoom,tostring(rgb),x,y))
    end end
    if arg[2] and style=='highlighter' then
        Screen.bb:writePNG(arg[2]..'/marker-final-'..zoom..'-'..tostring(rgb)..'.png')
    end
    c:_clearZoomCache();if c.background_cache then c.background_cache:free() end
    actual:free();Screen.bb:free()
  end
 end
end
-- Edge contacts on rotated buffers must own only their logical tile bytes;
-- copying a viewport with the parent stride can copy unrelated rows/padding.
for _,rgb in ipairs({false,true}) do
 Screen.isColorEnabled=function() return rgb end
 for rotation=0,3 do
  Screen.bb=BB.new(330,270,rgb and BB.TYPE_BBRGB32 or BB.TYPE_BB8)
  Screen.bb:setRotation(rotation);Screen.bb:fill(BB.COLOR_WHITE)
  local width,height=Screen.bb:getWidth(),Screen.bb:getHeight()
  local doc=Document:new(nil)
  local c=Canvas:new{document=doc,content={x=7,y=11,w=width-14,h=height-22}}
  c.dimen={x=0,y=0,w=width,h=height};c.highlighter_width=8;c.highlighter_color=160
  local x,y=width-17,height-21
  c:_beginStroke('highlighter',x-20,y-1,1);c:_extendStroke(x,y,1)
  local bytes,logical=0,0
  for _,tile in ipairs(c.live_ink.base.tiles) do
   bytes=bytes+tonumber(tile.bb.stride)*tile.bb.h
   logical=logical+tile.w*tile.h*(rgb and 4 or 1)
  end
  assert(bytes==logical,'ink snapshot retains framebuffer padding at rotation '..rotation)
  c:_endStroke()
  local actual=Screen.bb:copy();c:paintTo(Screen.bb,0,0)
  for py=0,height-1 do for px=0,width-1 do
   local a,b=actual:getPixel(px,py),Screen.bb:getPixel(px,py)
   assert(a:getR()==b:getR() and a:getG()==b:getG() and a:getB()==b:getB(),
    'edge contact left preview residue at rotation '..rotation)
  end end
  actual:free();Screen.bb:free()
 end
end
-- Compare append-only snapshot reuse against a fresh raster, including
-- overlapping translucent ink and an undo followed by a divergent edit.
for _,rgb in ipairs({false,true}) do
 local ffi=require('ffi')
 Screen.isColorEnabled=function() return rgb end
 Screen.bb=BB.new(320,400,rgb and BB.TYPE_BBRGB32 or BB.TYPE_BB8)
 local doc=Document:new(nil)
 local canvas=Canvas:new{document=doc,content={x=0,y=0,w=320,h=400}}
 local function add(i)
    local marker=i%5==0
    local stroke=Stroke:new{tool=marker and 'highlighter' or 'pen',width=marker and 16 or 3,
        tint=0x1FDD835,color=i%2==0 and 0x11E88E5 or 0}
    local x,y=20+i*37%230,25+i*41%340
    stroke:addPoint(x,y,1);stroke:addPoint(x+40,y+10,1)
    doc:addStroke(stroke)
 end
 local function compare()
    canvas:paintTo(Screen.bb,0,0)
    local ref=Screen.bb:copy()
    ref:fill(BB.COLOR_WHITE)
    canvas:_drawTemplate(ref)
    load('renderer').drawPage(ref,doc:getPage(),1,0,0,rgb)
    local bytes=tonumber(ref.stride)*ref.h
    assert(ffi.string(ref.data,bytes)==ffi.string(Screen.bb.data,bytes),'dense snapshot diverged')
    ref:free()
 end
 for i=1,400 do add(i) end
 compare()
 for i=401,425 do add(i) end
 compare()
 doc:undo();add(91);add(99);compare()
 doc:undo();doc:redo();compare()
 canvas:stop();Screen.bb:free()
end
Screen.bb=original
assert(fast>0,'no fast feedback')
if Device.input and Device.input.teardown then Device.input:teardown() end
print('native BB8/RGB32: colored pen/pencil/fountain/marker at 1x/2x match complete page exactly')
