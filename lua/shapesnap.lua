-- Recognizes a pen/marker stroke after the nib rests at its endpoint.
-- This module owns only the hold timer and recognition state; the caller
-- decides how to replace pixels and commit the resulting stroke.
local Shape = require("shape")
local Tuning = require("tuning")
local UIManager = require("ui/uimanager")
local Safe = require("safe")

local time = require("ui/time")

local ShapeSnap = {}
ShapeSnap.__index = ShapeSnap

function ShapeSnap.new(on_snap)
    local self = setmetatable({on_snap = on_snap}, ShapeSnap)
    self.callback = Safe.wrap("canvas:shape_snap", function() self:_onHold() end)
    return self
end

function ShapeSnap:cancel()
    if self.armed then UIManager:unschedule(self.callback) end
    self.armed = false
    self.stroke = nil
    self.snapped = false
end

function ShapeSnap:begin(stroke, x, y, line_style)
    self:cancel()
    if not stroke or (stroke.tool ~= "pen" and stroke.tool ~= "highlighter") then return end
    self.stroke = stroke
    self.anchor_x, self.anchor_y = x, y
    self.line_style = line_style
    self:_arm()
end

-- Moving the deadline is cheap. Only touch the UI queue when the existing
-- timer wakes up or recognition needs to restart after a failed attempt.
function ShapeSnap:_arm()
    self.anchor_time = time.now()
    if not self.armed then
        self.armed = true
        UIManager:scheduleIn(Tuning.hold_delay_ms / 1000, self.callback)
    end
end

function ShapeSnap:_onHold()
    if not self.armed then return end
    local remaining = Tuning.hold_delay_ms - time.to_ms(time.now() - self.anchor_time)
    if remaining > 0 then
        UIManager:scheduleIn(remaining / 1000, self.callback)
        return
    end
    self.armed = false
    self:trigger()
end

function ShapeSnap:moved(x, y)
    if not self.stroke or self.snapped then return end
    local dx, dy = x - self.anchor_x, y - self.anchor_y
    if dx * dx + dy * dy <= Tuning.hold_travel_sq then return end
    self.anchor_x, self.anchor_y = x, y
    if self.stroke:count() >= 4 then
        self:_arm()
    elseif self.armed then
        UIManager:unschedule(self.callback)
        self.armed = false
    end
end

function ShapeSnap:trigger()
    local stroke = self.stroke
    if not stroke or self.snapped or stroke:count() < 4 then return end
    local clean = Shape.recognize(stroke, self.line_style)
    if not clean then return end
    self.snapped = true
    self.on_snap(clean, stroke)
end

return ShapeSnap
