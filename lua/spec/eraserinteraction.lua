package.path='./?.lua;./spec/?.lua;'..package.path
local support=require('support');support.installStubs();require('uistubs').install({})
local clock=0
local time=require('ui/time');time.now=function() return clock end;time.to_ms=function(t) return t end
local UI=require('ui/uimanager');local scheduled={}
UI.scheduleIn=function(_,delay,fn) scheduled[fn]=delay end
UI.unschedule=function(_,fn) scheduled[fn]=nil end
local Device=require('device');local Screen=Device.screen
Screen.bb=support.FakeBB.new(600,800)
Screen.refreshUI=function() end;Screen.refreshFast=function() end
Device.input.TOOL_TYPE_PEN=1;Device.input.TOOL_TYPE_ERASER=2
local Canvas,Document,Stroke=require('canvas'),require('document'),require('stroke')
local function new()
 clock=0
 local d=Document:new(nil)
 local c=Canvas:new{document=d,content={x=0,y=50,w=600,h=750}}
 c.tool='eraser';c.eraser_mode='area';c.eraser_size=3
 return c,d
end
local function stroke(d,x,y)
 local s=Stroke:new{};for px=x-5,x+5 do s:addPoint(px,y) end;d:addStroke(s);return s
end
-- A discontinuity recovered by the outlier filter is a new local contact,
-- not a straight wipe from the old point to the new one.
local c,d=new();local middle=stroke(d,300,180)
c:_eraseAlong(50,180)
for _=1,require('tuning').outlier_limit do c:_eraseAlong(550,180) end
c:_endErase()
assert(d:getPage().strokes[1]==middle,'outlier recovery erased a straight bridge across the page')
-- Crossing outside the canvas must break the path before returning inside.
c,d=new();middle=stroke(d,300,180)
c:onStylusEvent{tool=2,id=1,x=50,y=180}
c:onStylusEvent{tool=2,id=1,x=50,y=5}
clock=100
c:onStylusEvent{tool=2,id=1,x=550,y=180}
c:onStylusEvent{tool=2,id=-1}
assert(d:getPage().strokes[1]==middle,'canvas exit/reentry erased a bridge')
-- Sample timestamps, rather than processing time after a slow refresh, keep
-- actual fast motion valid. A repeated stationary dab needs no model pass.
c,d=new();local passes=0
local erase=d.eraseAreaAlongPath
d.eraseAreaAlongPath=function(self,...) passes=passes+1;return erase(self,...) end
c.sample_time=10;c:_eraseAlong(100,180)
assert(c.last_sample_at==10,'eraser did not retain the accepted input timestamp')
for _=1,80 do c:_eraseAlong(100,180) end
assert(passes==1,'stationary eraser repeatedly clipped the same area')
c:_endErase()
-- At 2x, raw kernel samples must be batched before geometry, not just refresh.
c,d=new();c:setZoom(2);passes=0
erase=d.eraseAreaAlongPath
d.eraseAreaAlongPath=function(self,...) passes=passes+1;return erase(self,...) end
for x=100,180 do c:_zoomStylus({tool=2,id=1,x=x,y=250},'eraser') end
assert(passes<=2,'zoom eraser applied geometry for every queued sample')
c:_zoomStylus({tool=2,id=-1},'eraser')
assert(passes<=3,'release did not flush the final coalesced eraser path')
assert(not d._batch and not c.erase_path,'erase contact leaked pending work')
-- The same continuity protection applies to whole-stroke mode, and a
-- recovered contact still groups both local removals into one undo operation.
for _,mode in ipairs({'area','stroke'}) do
 c,d=new();c.eraser_mode=mode;c.eraser_size=8
 local left=stroke(d,50,180);middle=stroke(d,300,180);local right=stroke(d,550,180)
 local history=#d.undo_stack
 c:_eraseAlong(50,180)
 for _=1,require('tuning').outlier_limit do c:_eraseAlong(550,180) end
 c:_endErase()
 assert(#d:getPage().strokes==1 and d:getPage().strokes[1]==middle,'gap joined in '..mode)
 assert(#d.undo_stack==history+1,'recovery split the sweep undo group')
 d:undo()
 assert(d:getPage().strokes[1]==left and d:getPage().strokes[2]==middle and d:getPage().strokes[3]==right)
 d:redo();assert(#d:getPage().strokes==1)
 assert(not scheduled[c.erase_flush_cb] and not c.erase_flush_scheduled,'released eraser left a timer')
end
-- A queued turn is preserved, while an exactly straight continuation is
-- compacted. This checks actual model input rather than a smoothing helper.
c,d=new();local paths={}
d.eraseAreaAlongPath=function(_,path) paths[#paths+1]=path end
c:_eraseAlong(50,180);c:_eraseAlong(60,180)
for x=61,80 do c:_eraseAlong(x,180) end
c:_eraseAlong(80,200);c:_endErase()
local tail=paths[#paths]
assert(#tail==6 and tail[3]==80 and tail[4]==180 and tail[5]==80 and tail[6]==200,'turn was replaced by a straight chord')
-- A modal interruption ends the contact before its next page position.
c,d=new();middle=stroke(d,300,180)
c:_eraseAlong(50,180)
c.owner={}
local top=UI.getTopmostVisibleWidget
UI.getTopmostVisibleWidget=function() return {} end
c:onStylusEvent{tool=2,id=1,x=550,y=180}
UI.getTopmostVisibleWidget=top;c.owner=nil
assert(not c.erase_path and not d._batch,'modal interruption left a connected path')
c:_eraseAlong(550,180);c:_endErase()
assert(d:getPage().strokes[1]==middle,'modal return joined separate contacts')
-- Finger/raw erasing also prevents synchronous saves during contact.
c,d=new();local saves=0
d.save=function() saves=saves+1;return true end
c:_eraseAlong(100,180);c.autosave_cb()
assert(saves==0 and scheduled[c.autosave_cb],'eraser contact allowed an idle save')
c:_endErase();c.autosave_cb();assert(saves==1,'idle save did not resume after erase release')
-- Recognized open shapes erase as ink, without opening object controls.
for _,zoom in ipairs({1,2}) do
 for _,mode in ipairs({'area','stroke'}) do
  for _,kind in ipairs({'line','arrow'}) do
   c,d=new();c.eraser_mode=mode;c:setZoom(zoom)
   local shape=Stroke:new{shape_kind=kind,width=2,tool='pen'}
   shape:addPoint(100,180,1);shape:addPoint(300,180,1)
   if kind=='arrow' then
    shape:addPoint(280,170,1);shape:addPoint(300,180,1);shape:addPoint(280,190,1)
   end
   d:addStroke(shape);local history=#d.undo_stack
   c:_eraseAlong(200,180);c:_endErase()
   assert(not c.selected_strokes and not c.lasso_menu,'eraser selected '..kind)
   if mode=='stroke' then assert(#d:getPage().strokes==0,'whole shape survived eraser')
   else
    assert(#d:getPage().strokes==2,'shape midpoint was not split')
    for _,part in ipairs(d:getPage().strokes) do
     assert(not part.shape_kind,'partial ink kept shape handles')
     assert(not part:hitTestPath({200,180},3),'erased midpoint survived')
    end
   end
   assert(#d.undo_stack==history+1,'shape erasing did not form one undo action')
   d:undo();assert(#d:getPage().strokes==1 and d:getPage().strokes[1]==shape,'undo lost original shape')
   d:redo();assert(d:getPage().strokes[1]~=shape,'redo restored erased shape')
  end
 end
end
print('eraser interaction: discontinuity, canvas reentry, input clock, stationary nib and 2x coalescing passed')

-- A fresh eraser gesture must start autosave itself, after its undo batch commits.
for _,zoom in ipairs({1,2}) do
 c,d=new();c:setZoom(zoom);stroke(d,150,180)
 d.undo_stack={};d.redo_stack={};d.dirty=false
 scheduled[c.autosave_cb]=nil
 local committed=false
 c.on_change=function() if not d._batch then committed=d:canUndo() end end
 c:_eraseAlong(150,180);c:_endErase()
 assert(committed,'eraser did not notify after committing undo')
 assert(scheduled[c.autosave_cb]==2.5,'eraser release did not arm autosave')
 local saved=false;d.save=function() saved=true;d.dirty=false;return true end
 c.autosave_cb();assert(saved,'eraser changes did not reach idle save')
 c:_eraseAlong(450,500);c:_endErase()
 assert(not scheduled[c.autosave_cb],'empty eraser gesture armed autosave')
end

-- A hit just before the repaint deadline must only wait the remaining gap.
c,d=new()
stroke(d,60,180);stroke(d,100,180)
c:_eraseAlong(60,180)
local interval=require('tuning').erase_repaint_ms
clock=interval-8
c:_eraseAlong(100,180)
assert(scheduled[c.erase_flush_cb]==0.008,'extra delay after eraser hit: '..tostring(scheduled[c.erase_flush_cb]))
clock=interval
c.erase_flush_cb()
assert(not c.erase_pending and not scheduled[c.erase_flush_cb])
c:_endErase()
