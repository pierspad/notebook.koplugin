package.path = './?.lua;./spec/?.lua;' .. package.path
local support = require('support')
support.installStubs()
local rec = require('uistubs').install({})
local Device = require('device')
Device.screen.bb = support.FakeBB.new(600,800)
Device.screen.refreshFast = function() end
Device.screen.refreshUI = function() end
Device.input = {TOOL_TYPE_FINGER=0, TOOL_TYPE_PEN=1, TOOL_TYPE_ERASER=2, TOOL_TYPE_HIGHLIGHTER=3,
    pen_slot=15,
    registerStylusCallback=function(self, cb) self.stylus_callback=cb end,
    unregisterStylusCallback=function(self) self.stylus_callback=nil end}
local Canvas, Document, Shape, Stroke = require('canvas'), require('document'), require('shape'), require('stroke')
local UI, Safe = require('ui/uimanager'), require('safe')
G_reader_settings={readSetting=function() end,saveSetting=function() end}
local function pen(c, x, y, release)
    c:onStylusEvent({slot=15,tool=1,id=release and -1 or 1,x=x,y=y})
    assert(not Safe.failed, 'stylus handler faulted')
end
local doc = Document:new('/tmp/notebook-tools.scribe')
local c = Canvas:new{document=doc}
c.tool='shape'; c.shape_kind='rectangle'
pen(c,100,150); pen(c,300,350); pen(c,300,350,true)
assert(#doc:getPage().strokes==1, 'one drag makes one shape')
local original=doc:getPage().strokes[1]
assert(original.shape_kind=='rectangle' and original.x_max==300)
assert(c.selected_strokes[1]==original, 'new shape selected for resizing')
pen(c,300,350); pen(c,400,450); pen(c,400,450,true)
local resized=doc:getPage().strokes[1]
assert(#doc:getPage().strokes==1 and resized.x_max==400 and resized.y_max==450, 'resize replaces shape')
doc:undo(); assert(doc:getPage().strokes[1]==original, 'resize undo restores original')
doc:redo(); assert(doc:getPage().strokes[1]==resized, 'resize redo')
assert(Stroke:deserialize(resized:serialize()).shape_kind=='rectangle', 'shape metadata round trips')
assert(resized:clone().shape_kind=='rectangle', 'clipboard keeps geometry')
local east_x, east_y = resized.x_max, (resized.y_min+resized.y_max)/2
assert(c:_shapeHandleAt(resized,east_x,east_y)=='e', 'right edge resize handle missing')
local rotate_x = resized.x_max + Device.screen:scaleBySize(42)
local rotate_y = east_y
assert(c:_shapeHandleAt(resized,rotate_x,rotate_y)=='rotate', 'rotation handle missing')
pen(c,rotate_x,rotate_y)
pen(c,rotate_y+100,rotate_x)
pen(c,rotate_y+100,rotate_x,true)
local rotated=doc:getPage().strokes[1]
assert(rotated~=resized and rotated.shape_kind=='rectangle', 'rotation did not replace the shape')
doc:undo(); assert(doc:getPage().strokes[1]==resized, 'rotation undo restores original')
doc:redo(); assert(doc:getPage().strokes[1]==rotated, 'rotation redo restores figure')
c:_deselectLasso()
doc:undo(); assert(doc:getPage().strokes[1]==resized, 'rotation undo preserves later tests')
for _,kind in ipairs({'square','circle'}) do
    local shape=Shape.create(kind,300,350,100,100,3)
    assert(math.abs((shape.x_max-shape.x_min)-(shape.y_max-shape.y_min))<0.01, 'aspect ratio retained')
end
c:_deselectLasso()
local ink=Stroke:new{width=3}; ink:addPoint(120,200); ink:addPoint(200,200); doc:addStroke(ink)
c.tool='eraser'; c.eraser_mode='stroke'; c:_eraseAlong(150,200)
c.last_erase_x, c.last_erase_y=nil,nil
c:_eraseAlong(100,200)
assert(not c.selected_strokes, 'shape selection deferred while erasing')
c:_endErase()
assert(#doc:getPage().strokes==1 and doc:getPage().strokes[1]==resized, 'only ink erased')
assert(c.selected_strokes[1]==resized, 'shape selected after erasing ends')
pen(c,500,750); pen(c,500,750,true)
assert(not c.selected_strokes and #doc:getPage().strokes==1, 'outside tap only deselects')
for _, mode in ipairs({'area','stroke'}) do
    local targets={}
    if mode=='area' then doc:eraseAreaAlongPath({100,150,400,150},30,targets)
    else doc:eraseAlongPath({100,150,400,150},30,targets) end
    assert(targets[resized] and doc:getPage().strokes[1]==resized, 'eraser preserves shapes in both modes')
end
local Gallery=require('gallery')
local g=Gallery:new{}
local a,b={path='a'},{path='b'}
g.selection={}; g.cards={{item=a,dimen={x=10,y=10,w=20,h=20}}, {item=b,dimen={x=60,y=10,w=20,h=20}}}
UI.getTopmostVisibleWidget=function() return g end
g:_listenForSelectionPen()
g._layout=function() end; g._repaint=function() end
local cb=Device.input.stylus_callback
assert(cb(nil,{id=1,x=15,y=15}))
cb(nil,{id=1,x=75,y=15}); cb(nil,{id=-1,x=75,y=15})
assert(g.selection.a and g.selection.b, 'raw stylus sweep selects intermediate cards')
cb(nil,{id=1,x=15,y=15}); cb(nil,{id=-1,x=15,y=15})
assert(not g.selection.a and g.selection.b, 'pen tap toggles selection')
UI.getTopmostVisibleWidget=function() return {} end
assert(not cb(nil,{id=1,x=15,y=15}), 'pen must reach dialog over gallery')
g:onCloseWidget(); assert(not Device.input.stylus_callback, 'gallery unregisters callback')
local nb=require('notebook'):new{document=doc}
assert(nb.clock_inset.width > 0, "clock has no leading space")
local gaps={nb.clock_inset.width+nb.toolbar_content[3].width,nb.toolbar_content[6].width,
    nb.toolbar_content[10].width,nb.toolbar_content[16].width}
table.sort(gaps)
assert(gaps[4]-gaps[1] <= 1, 'toolbar surplus was not split evenly')
assert(nb.canvas.pen_color==0 and nb.canvas.shape_color==0
    and nb.canvas.highlighter_color==0x1FDD835,
    'fresh notebook colors must be black pen, yellow marker, black shapes')
nb:paintTo(Device.screen.bb,0,0)
nb:_showToolOptions(1)
local menu=rec.shown[#rec.shown]
assert(menu.footer and menu.anchor==nb.tool_buttons[1].dimen, 'pen sizes anchored to pen')
local selected_rows=0
for _,item in ipairs(menu.action_rows) do
    if item.row.selected then selected_rows=selected_rows+1 end
end
assert(selected_rows==3, 'pen menu marks unselected rows as selected')
assert(menu.actions[4].icon=='notebook.line' and menu.actions[5].icon=='notebook.arrow',
    'pen shape icons are missing')
assert(menu.actions[6].selected(), 'black pen color is not preselected')
assert(nb.ges_events == nil or nb.disable_double_tap == false, 'notebook does not enable double tap')
assert(nb.tool_buttons[1].ges_events.DoubleTap, 'tool has no double-tap option gesture')
assert(menu.disable_double_tap == false, 'open menu disables double tap')
local widths={2,5,9,14,22}
for i,choice in ipairs(menu.footer.choices) do
    assert(choice.value==widths[i], 'pen width progression is wrong at '..i)
end
local closed_before=#rec.closed
menu.footer.choices[4]:onTap()
assert(nb.canvas.pen_width==14 and #rec.closed==closed_before,
    'choosing a width closed the menu or did not apply')
menu.action_rows[2].row:onTap()
assert(#rec.closed==closed_before, 'choosing a pen style closed the menu')
assert(menu.actions[6].swatch=='black' and menu.actions[7].swatch=='white'
    and menu.actions[8].swatch=='red' and menu.actions[13].swatch=='purple',
    'pen color palette is missing swatches')
menu.actions[8].callback()
assert(nb.canvas.pen_color==0x1E53935, 'color choice was not applied to the pen')
assert(menu.footer:getSize().w==menu.width,
    'size choices do not fill the menu width')

-- A tool menu must not turn the first contact on the page into a sacrificial
-- "close" tap. The same pen/finger gesture that dismisses it starts drawing.
local outside_doc=Document:new('/tmp/notebook-menu-draw.scribe')
local outside_nb=require('notebook'):new{document=outside_doc}
outside_nb:paintTo(Device.screen.bb,0,0)
outside_nb:_showToolOptions(1)
local outside_menu=rec.shown[#rec.shown]
outside_menu:paintTo(Device.screen.bb,0,0)
UI.getTopmostVisibleWidget=function() return outside_menu end
local close_count=#rec.closed
outside_nb.canvas:onStylusEvent{slot=15,tool=1,id=1,x=1700,y=2200}
assert(#rec.closed==close_count+1 and outside_nb.canvas.stroke,
    string.format('pen contact outside an open tool menu was discarded (closed %d→%d, stroke %s, panel %d,%d %dx%d, content %d,%d %dx%d)',
        close_count,#rec.closed,tostring(outside_nb.canvas.stroke~=nil),
        outside_menu.panel.dimen.x,outside_menu.panel.dimen.y,outside_menu.panel.dimen.w,outside_menu.panel.dimen.h,
        outside_nb.canvas.content.x,outside_nb.canvas.content.y,outside_nb.canvas.content.w,outside_nb.canvas.content.h))
UI.getTopmostVisibleWidget=function() return outside_nb end
outside_nb.canvas:onStylusEvent{slot=15,tool=1,id=-1,x=1720,y=2200}
assert(#outside_doc:getPage().strokes==1,
    'pen stroke that dismissed the menu was not recorded')

outside_nb:_showToolOptions(1)
outside_menu=rec.shown[#rec.shown]
outside_menu:paintTo(Device.screen.bb,0,0)
outside_nb.canvas.draw_with_finger=true
outside_nb.canvas.pen_down=false
outside_nb.canvas.pen_left_at=nil
close_count=#rec.closed
outside_menu:onDrawOutside(nil,{pos={x=1650,y=2100}})
outside_nb.canvas:onTouchPan(nil,{pos={x=1700,y=2100}})
outside_nb.canvas:onTouchRelease(nil,{pos={x=1700,y=2100}})
assert(#rec.closed==close_count+1 and #outside_doc:getPage().strokes==2,
    'finger stroke outside an open tool menu was discarded')
UI.getTopmostVisibleWidget=function() return nil end

local eraser=nb.tool_buttons[3].dimen
menu:onToolHold(nil,{pos={x=eraser.x+1,y=eraser.y+1}})
local switched=rec.shown[#rec.shown]
assert(switched~=menu and switched.anchor==eraser,
    'holding another tool did not replace the open menu')
assert(nb.canvas.tool=='eraser' and nb.tool_buttons[3].selected and not nb.tool_buttons[1].selected,
    'opening another tool menu did not select that tool')
for _,i in ipairs({2,3,5,6}) do
    nb:_showToolOptions(i)
    menu=rec.shown[#rec.shown]
    assert(menu.anchor==nb.tool_buttons[i].dimen, 'popover anchored to its tool')
    if i==5 then assert(#menu.actions==13)
    elseif i==6 then assert(#menu.actions==8 and menu.header)
    else assert(menu.footer) end
end
nb:_showToolOptions(5)
local shape_menu=rec.shown[#rec.shown]
assert(shape_menu.actions[5].text=='Filled shape' and shape_menu.actions[5].icon=='notebook.shape',
    'filled shape option missing')
assert(not shape_menu.actions[5].selected(), 'filled shape should default to outline')
shape_menu.actions[5].callback()
assert(nb.canvas.shape_fill==true, 'filled shape toggle was not applied')
assert(shape_menu.actions[6].selected(), 'black shape color is not preselected')
assert(shape_menu.actions[4].text=='Triangle' and shape_menu.actions[4].icon=='notebook.triangle',
    'triangle option missing')
shape_menu.actions[4].callback()
assert(nb.canvas.shape_kind=='triangle', 'triangle selection was not applied')
nb:_showToolOptions(2)
local marker_menu=rec.shown[#rec.shown]
assert(marker_menu.actions[7].selected(), 'yellow marker color is not preselected')
local text_menu=menu
local expected_icons={'E','E','M','B','I','U̲'}
for i,expected in ipairs(expected_icons) do
    assert(text_menu.actions[i].icon_text==expected,
        'text option '..i..' has no specific icon')
end
assert(text_menu.actions[7].section=='Background'
    and text_menu.actions[7].text=='White'
    and text_menu.actions[8].text=='Transparent',
    'text background is not an explicit two-choice section')
nb.canvas.text_bold=true
nb:_editText(nil,120,220)
local editor=rec.shown[#rec.shown]
local styles={}
for _,row in ipairs(editor.buttons) do
    for _,button in ipairs(row) do
        if button.text then styles[button.text]=button end
        if button.id then styles[button.id]=button end
    end
end
assert(#editor.buttons==2 and #editor.buttons[1]==5 and #editor.buttons[2]==5 and editor.text_height==1 and editor.inputtext_class.skip_paint,
    'text editor is not the compact page-preview variant')
local anchor=editor.movable.anchor()
assert(math.abs(anchor.x-120)<=2 and math.abs(anchor.y-220)<=2 and anchor.w>0 and anchor.h>0,
    'compact controls are not anchored to avoid the edited text')
assert(styles.B.selected_func() and not styles.I.selected_func()
    and not styles['U̲'].selected_func(),'text style selection is not shown')
styles.I.callback()
assert(styles.I.selected_func(),'toggled text style did not remain selected')
editor.input='Live on page'; editor.strike_callback()
assert(nb.canvas.text_preview.text=='Live on page','typed text is not previewed on the page')
styles.bg_toggle.callback()
assert(nb.canvas.text_preview.text_background, 'white preview not applied')
styles.bg_toggle.callback()
assert(not nb.canvas.text_preview.text_background, 'transparent preview not applied')
editor.input='ab'; editor._input_widget={charlist={'a','b'},charpos=2}; editor.strike_callback()
assert(nb.canvas.text_preview.text=='ab' and nb.canvas.text_preview.cursor_pos==2,
    'cursor must not change the stored text or wrapping')
styles['✕'].callback()
assert(not nb.canvas.text_preview and #doc:getPage().strokes==1,
    'cancelling compact text input did not restore the page')
nb.canvas.tool='text'
nb.canvas.draw_with_finger=true
nb.canvas.pen_down=nil
nb.canvas.pen_left_at=nil
nb.canvas.selected_strokes=nil
nb.canvas.selection_bbox=nil
local shown_before_touch=#rec.shown
nb.canvas:onTouchStart(nil,{pos={x=160,y=260}})
nb.canvas:onTouchRelease(nil,{pos={x=160,y=260}})
local touch_editor
for i=shown_before_touch+1,#rec.shown do
    if rec.shown[i].getInputText then touch_editor=rec.shown[i]; break end
end
assert(touch_editor and touch_editor.getInputText,
    'finger text placement did not open the editor on release')
local function validTransparentTree(widget)
    if type(widget)~='table' then return true end
    assert(not (widget.style=='solid' and widget.background==nil),
        'transparent text controls left a paintable separator with no color')
    for _,child in ipairs(widget) do validTransparentTree(child) end
end
if touch_editor.button_table then
    validTransparentTree(touch_editor.button_table.container)
end
touch_editor.buttons[1][1].callback()
local drag_text=require('textobject').create('Move',100,100,240,26,{text_background=false})
nb.canvas.selected_strokes={drag_text}
nb.canvas:_useOpaqueTextDuringDrag()
assert(drag_text.text_background==true,
    'transparent text is not made opaque during drag')
nb.canvas:_restoreTextAfterDrag()
assert(drag_text.text_background==false,
    'text background style was not restored after drag')
nb.canvas.selected_strokes=nil
local ticks_before=#rec.ticks
local dirty_before=#rec.dirty
nb:onShow()
assert(nb.clock_tick and #rec.ticks>ticks_before and #rec.dirty>dirty_before,
    'notebook clock was not initialized and scheduled')
local scheduled_before=#rec.ticks
nb.clock_tick()
assert(#rec.ticks>scheduled_before,
    'notebook clock did not schedule its next minute update')
Canvas.clipboard={ink:clone()}
local before_tap=#doc:getPage().strokes
local tap_lasso=Stroke:new{tool='lasso',width=2}
tap_lasso:addPoint(450,500,1)
c.stroke=tap_lasso
c:_endStroke()
assert(#doc:getPage().strokes==before_tap,
    'a lasso tap pasted clipboard content without an explicit Paste action')
local n=select('#',Safe.call('nil values',function() return 1,nil,3,nil end))
assert(n==4, 'protected calls preserve nil results')
local selected_shape=doc:getPage().strokes[1]
c:_showLassoMenu({selected_shape})
c.lasso_menu.on_delete()
assert(#doc:getPage().strokes==0, 'explicit delete removes preserved shape')
doc:undo(); assert(doc:getPage().strokes[1]==selected_shape, 'shape delete is undoable')
local free_doc=Document:new('/tmp/notebook-freehand.scribe')
local free_canvas=Canvas:new{document=free_doc}
free_canvas.tool='pen'
pen(free_canvas,100,100)
pen(free_canvas,200,100)
pen(free_canvas,200,200)
pen(free_canvas,100,200)
pen(free_canvas,100,100)
pen(free_canvas,100,100,true)
assert(not free_doc:getPage().strokes[1].shape_kind,
    'freehand pen stroke became a geometric shape')
local snap_doc=Document:new('/tmp/notebook-hold-snap.scribe')
local snap_canvas=Canvas:new{document=snap_doc}
snap_canvas.line_style='arrow'
snap_canvas:_beginStroke('pen', 100, 400, 1)
for x=110,300,10 do snap_canvas:_extendStroke(x,400,1) end
assert(snap_canvas.shape_snap.stroke==snap_canvas.stroke,
    'hold recognition did not track the live pen stroke')
snap_canvas.shape_snap:trigger()
assert(snap_canvas.stroke.shape_kind=='arrow',
    'holding a straight pen stroke did not create the chosen arrow')
snap_canvas:_endStroke()
assert(snap_doc:getPage().strokes[1].shape_kind=='arrow',
    'held arrow was not committed to the document')
local normal_canvas = Canvas:new{document=Document:new('/tmp/normal.scribe')}
assert(normal_canvas:_resolveDebugLogPath() == nil, 'normal notebook does not activate debug log')
local debug_canvas = Canvas:new{document=Document:new('/tmp/_debug_.scribe')}
assert(debug_canvas:_resolveDebugLogPath() ~= nil, '_debug_.scribe notebook activates debug log')
local debug_canvas_upper = Canvas:new{document=Document:new('/tmp/_DEBUG_.scribe')}
assert(debug_canvas_upper:_resolveDebugLogPath() ~= nil, 'case-insensitive _DEBUG_.scribe activates debug log')
print('tools passed: pen menus, raw selection, shape creation/resize/undo, eraser, freehand, debug path resolution')

-- Accepted toolbar actions finish selection even during stylus palm grace.
do
 local toolbar_nb=require('notebook'):new{document=Document:new('/tmp/toolbar-selection.scribe')}
 local canvas=toolbar_nb.canvas
 local shape=Shape.create('rectangle',200,400,500,700,2,0,false)
 canvas.document:addStroke(shape)
 local calls=0
 local action=toolbar_nb:_actionButton{icon='view-refresh',icon_size=20,width=40,
  callback=function()
   assert(not canvas.selected_strokes and not canvas.lasso_menu,'toolbar action kept selection')
   calls=calls+1
  end}
 canvas:_showLassoMenu({shape})
 assert(canvas.lasso_menu.active_widgets and canvas.lasso_menu.active_widgets[1]==toolbar_nb,
  'floating selection menu did not expose the notebook event target')
 canvas.pen_left_at=require('ui/time').now()
 action.callback()
 assert(calls==1,'toolbar action was swallowed')
end
print('toolbar selection: accepted actions dismiss during pen grace')

-- Exercise the real tool callbacks and count refreshes after layout.
do
    local book=require('notebook'):new{document=Document:new('/tmp/menu-budget.scribe')}
    book:paintTo(Device.screen.bb,0,0)
    local before_open=#rec.dirty
    book:_openToolOptions(1)
    assert(#rec.dirty==before_open+1,"active tool repainted toolbar on open")
    local panel=rec.shown[#rec.shown]
    panel:paintTo(Device.screen.bb,0,0)
    local area=panel.panel.dimen
    local circle=Device.screen.bb.paintCircle
    Device.screen.bb.paintCircle=function() error("pixel-wise swatch redraw") end
    local old_top=UI.getTopmostVisibleWidget
    UI.getTopmostVisibleWidget=function() return panel end
    local opening=rec.dirty[#rec.dirty]
    local mode,shown=opening.mode()
    assert(mode=="ui" and shown==area,"opening used pre-layout coordinates")
    local n=#rec.dirty
    panel.action_rows[8].row:onTap()
    assert(book.canvas.pen_color==0x1E53935 and book.canvas.tool=='pen')
    assert(#rec.dirty==n+1,'color change also repainted toolbar')
    local r=rec.dirty[#rec.dirty].region
    assert(not rec.dirty[#rec.dirty].widget,"repainted whole menu for a color")
    Device.screen.bb.paintCircle=circle
    UI.getTopmostVisibleWidget=old_top
    assert(r and r.h<area.h and r.w<=area.w,'color change refreshed entire menu')
    panel.action_rows[8].row:onTap()
    assert(#rec.dirty==n+1,'repeated color incurred a refresh')
    panel.action_rows[2].row:onTap()
    assert(book.tool_buttons[1].icon=='notebook.fountain' and #rec.dirty==n+3)
    n=#rec.dirty
    panel.footer.choices[5]:onTap()
    r=rec.dirty[#rec.dirty].region
    assert(#rec.dirty==n+1 and r.h<area.h and book.canvas.pen_width==22,"width repainted menu")
    panel.footer.choices[5]:onTap()
    assert(#rec.dirty==n+1,"duplicate width repaint")
    -- Neither a covered menu nor a suspended one can write into another view.
    local color=panel.action_rows[9].row
    local paint=color.paintTo
    color.paintTo=function() error("direct paint over overlay") end
    UI.getTopmostVisibleWidget=function() return {covers_fullscreen=true} end
    color:onTap()
    assert(rec.dirty[#rec.dirty].widget==panel and not Safe.failed)
    UI.getTopmostVisibleWidget=function() return panel end
    book.canvas.suspended=true
    panel.action_rows[8].row:onTap()
    assert(rec.dirty[#rec.dirty].widget==panel and not Safe.failed)
    book.canvas.suspended=false
    UI.getTopmostVisibleWidget=old_top
    color.paintTo=paint
    panel:onCloseWidget()
    r=rec.dirty[#rec.dirty].region
    assert(r and r.w==area.w and r.h==area.h,'closing popover refreshed entire screen')
end
