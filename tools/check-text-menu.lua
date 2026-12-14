-- Native menu bounds, size/style preview, cursor layout reuse and screenshots.
require('setupkoenv')
G_defaults=require('luadefaults'):open()
G_reader_settings=require('luasettings'):open('/tmp/text-menu-settings.lua')
local Device=require('device');require('document/canvascontext'):init(Device)
G_reader_settings:saveSetting('language',arg[3] or 'en')
local dir,out=assert(arg[1]),assert(arg[2]);local load=dofile(dir..'/loader.lua')(dir)
local Icon=require('ui/widget/iconwidget');local iconinit=Icon.init
Icon.init=function(self)
 if self.icon and self.icon:match('^notebook%.') then self.file=dir..'/icons/'..self.icon..'.svg' end
 return iconinit(self)
end
local Screen=Device.screen;Screen.refreshFast=function() end;Screen.refreshUI=function() end
local nb=load('notebook'):new{document=load('document'):new('/tmp/text-menu.scribe')}
nb:paintTo(Screen.bb,0,0)
-- Compare the fast span path with KOReader's original pixel circles.
local function checkSwatch(swatch)
    local BB,ffi=require('ffi/blitbuffer'),require('ffi')
    local size=swatch.dimen.w
    local mid,outer,inner=math.floor(size/2),math.floor(size*0.36),math.floor(size*0.27)
    local selected=swatch.selected
    local original=Screen.isColorEnabled
    for _,rgb in ipairs({false,true}) do
        Screen.isColorEnabled=function() return rgb end
        local actual=BB.new(size,size,rgb and BB.TYPE_BBRGB32 or BB.TYPE_BB8)
        for _,state in ipairs({false,true}) do
            swatch.selected=state
            actual:fill(state and BB.COLOR_BLACK or BB.COLOR_WHITE)
            local ref=actual:copy()
            swatch:paintTo(actual,0,0)
            if state then
                ref:paintCircle(mid,mid,outer,swatch.color=='black' and BB.COLOR_WHITE or BB.COLOR_BLACK)
            end
            ref:paintCircle(mid,mid,state and inner or outer,actual:getPixel(mid,mid))
            if swatch.color=='white' and not state then
                ref:paintCircle(mid,mid,outer,BB.COLOR_BLACK)
                ref:paintCircle(mid,mid,inner,BB.COLOR_WHITE)
            end
            local bytes=tonumber(ref.stride)*ref.h
            assert(ffi.string(actual.data,bytes)==ffi.string(ref.data,bytes),'circle raster mismatch')
            ref:free()
        end
        actual:free()
    end
    swatch.selected=selected
    Screen.isColorEnabled=original
end
local menu;local UI=require('ui/uimanager');UI.show=function(_,w) menu=w end
for _,index in ipairs(arg[4]=="editor-only" and {} or {1,2,5,6}) do
 nb:paintTo(Screen.bb,0,0)
 nb:_openToolOptions(index)
 local underlay=Screen.bb:copy()
 menu:paintTo(Screen.bb,0,0)
 local d=menu.panel.dimen
 assert(d.y>=menu.anchor.y+menu.anchor.h,"menu overlaps the tool buttons")
 assert(d.x>=0 and d.y>=0 and d.x+d.w<=Screen:getWidth() and d.y+d.h<=Screen:getHeight(),
    string.format('menu %d outside screen: %d,%d %dx%d',index,d.x,d.y,d.w,d.h))
 Screen.bb:writePNG(out..'/menu-'..index..'-'..Screen:getWidth()..'.png')
 -- Reconstruct the panel using only requested refresh rectangles. Compare
 -- against the actual native paint, including paired rows and translated labels.
 local function checkRefresh(row)
    local ffi=require('ffi')
    local expected=Screen.bb:copy()
    local requests={}
    local dirty,top=UI.setDirty,UI.getTopmostVisibleWidget
    UI.getTopmostVisibleWidget=function() return menu end
    UI.setDirty=function(_,widget,mode,region)
        assert((widget==nil or widget==menu) and mode=='ui' and region and region.h<d.h,'unbounded tool refresh')
        requests[#requests+1]=region
        assert(widget==nil,'option queued a full menu paint')
    end
    row:onTap()
    UI.setDirty,UI.getTopmostVisibleWidget=dirty,top
    for _,r in ipairs(requests) do
        expected:blitFrom(Screen.bb,r.x,r.y,r.x,r.y,r.w,r.h)
    end
    -- Render rounded edges over the same paper, not the previous antialiasing.
    Screen.bb:blitFrom(underlay,d.x,d.y,d.x,d.y,d.w,d.h)
    menu:paintTo(Screen.bb,0,0)
    local bytes=tonumber(expected.stride)*expected.h
    assert(ffi.string(expected.data,bytes)==ffi.string(Screen.bb.data,bytes),'refresh missed changed pixels')
    expected:free()
 end
 if menu.footer then checkRefresh(menu.footer.choices[4]) end
 -- Exercise every colour with real KOReader widgets, including deselection
 -- of the previous colour. Base Widget deliberately has no free() method.
 for _,item in ipairs(menu.action_rows) do
    if item.action.swatch then
        local swatch=item.row.icon_widget
        assert(not swatch.free,'native swatch unexpectedly owns a buffer')
        checkSwatch(swatch)
        checkRefresh(item.row)
        assert(item.row.icon_widget==swatch and swatch.selected,'colour selection failed')
    end
 end
 underlay:free()
 if index==6 then
    local picker=menu.header
    local initial=picker.sample._text_widget
    picker:step(2)
    assert(nb.canvas.text_size==28 and picker.sample.font_size==28,'size step not reflected')
    assert(not initial._bb,'old preview buffer leaked')
    for _=1,60 do picker:step(2) end
    assert(nb.canvas.text_size==96 and not picker.plus.enabled_func(),'upper bound failed')
    for i=1,6 do menu.action_rows[i].row:onTap() end
    assert(picker.sample.font_family=='mono' and picker.sample.text_italic and picker.sample.text_bold
        and picker.sample.text_underline,'sample ignores selected typography')
    menu:paintTo(Screen.bb,0,0)
    Screen.bb:writePNG(out..'/menu-text-max-'..Screen:getWidth()..'.png')
    local glyphs=picker.sample._text_widget
    menu:onCloseWidget()
    assert(not glyphs._bb and not picker.sample,'closing menu leaked the sample')
 else
    menu:onCloseWidget()
 end
end
nb:paintTo(Screen.bb,0,0)
local paper=Screen.bb:copy()
nb.canvas.text_bold=true;nb.canvas.text_italic=true;nb.canvas.text_underline=true
nb:_editText(nil,20,180)
local dialog=menu;dialog._input_widget:addChars('Testo à 日本語')
local preview=nb.canvas.text_preview;local widget=preview._text_widget
-- Move the real input cursor; the preview must retain its native text layout.
dialog._input_widget.charpos=3;dialog.strike_callback()
assert(nb.canvas.text_preview==preview and preview._text_widget==widget,'cursor rebuilt the text layout')
local actual=Screen.bb:copy()
local reference=paper:copy()
load('renderer').drawStroke(reference,preview,nb.canvas.content)
for py=0,Screen:getHeight()-1 do for px=0,Screen:getWidth()-1 do
    assert(actual:getPixel(px,py):getColor8().a==reference:getPixel(px,py):getColor8().a,
        string.format('partial caret mismatch %d,%d',px,py))
end end
-- A one-pixel clip is the worst case for physical-stride fill shortcuts.
local narrow=paper:copy()
local cx,cy,cw,ch=load('textobject').caretBounds(preview)
load('renderer').drawStroke(narrow,preview,{x=cx,y=cy,w=cw,h=ch})
for py=0,Screen:getHeight()-1 do for px=0,Screen:getWidth()-1 do
    local inside=px>=cx and px<cx+cw and py>=cy and py<cy+ch
    local wanted=(inside and reference or paper):getPixel(px,py):getColor8().a
    assert(narrow:getPixel(px,py):getColor8().a==wanted,'narrow text clip painted outside its region')
end end
narrow:free();reference:free();paper:free();actual:free()
dialog:paintTo(Screen.bb,0,0)
-- Persistent selected colors must survive Button's native tap feedback.
for _, entry in ipairs({{"bold_toggle","text_bold"},{"italic_toggle","text_italic"},
    {"underline_toggle","text_underline"}}) do
    local button=assert(dialog.button_table.button_by_id[entry[1]])
    assert(not button.checked_func,'format button still appends a checkmark')
    for _=1,2 do
        button:onTapSelectButton()
        preview=nb.canvas.text_preview
        local selected=preview[entry[2]]
        local expected=selected and 0 or 255
        assert(button.frame.background:getColor8().a==expected,'format background lost selection')
        assert(button.label_widget.fgcolor:getColor8().a==255-expected,'format symbol not inverted')
    end
end
widget=preview._text_widget
Screen.bb:fill(require('ffi/blitbuffer').COLOR_WHITE)
dialog:paintTo(Screen.bb,0,0)
Screen.bb:writePNG(out..'/text-editor-selected-'..Screen:getWidth()..'.png')
local underlined=preview.text_underline
dialog.buttons[1][5].callback()
assert(preview._text_widget==widget and preview.text_underline~=underlined,'underline rebuilt glyphs')
dialog.buttons[2][1].callback()
assert(preview._text_widget==widget,'background toggle rebuilt glyphs')
dialog.buttons[1][1].callback()
assert(not widget._bb,'editor layout not freed on cancel')
print('native text menus fit; size limits/styles update; cursor and decoration changes reuse glyph layout')
