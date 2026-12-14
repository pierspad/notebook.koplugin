-- AUTO can leave parts of the previous window visible on a Scribe even
-- when the whole gallery is already in the framebuffer. Request KOReader's
-- non-flashing grayscale path only where the backend identifies it as REAGL.
local Screen = require("device").screen
local ScreenRefresh = {}

function ScreenRefresh.hasReagl()
    return Screen.refreshPartial and Screen._isREAGLWaveFormMode
        and Screen.waveform_partial ~= nil and Screen:_isREAGLWaveFormMode(Screen.waveform_partial)
end

function ScreenRefresh.page()
    return ScreenRefresh.hasReagl() and "partial" or "ui"
end

-- Unmapping exposes Home and triggers a full Amazon repaint over KOReader.
-- Keep one connection after the first launch until sleep or process exit.
local disconnect, started
local function connect()
    if require("device").model == "KindleScribe" and os.getenv("AWESOME_STOPPED") == "yes" then
        return require("kindlewindow")()
    end
end

function ScreenRefresh.show(open)
    if disconnect then return end
    local ok, close = pcall(open or connect)
    if ok and close then
        disconnect = close
        started = true
    end
end

function ScreenRefresh.suspend()
    if disconnect then
        disconnect()
        disconnect = nil
    end
end

function ScreenRefresh.resume()
    if started then ScreenRefresh.show() end
end

return ScreenRefresh
