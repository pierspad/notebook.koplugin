-- KOReader paints /dev/fb0 directly. Stopping awesome leaves Amazon Home
-- mapped, so X can still paint covers over that memory. An opaque X window
-- without a background clips those paints without clearing the framebuffer.
-- Use XCB so a disconnected server doesn't trigger Xlib's fatal I/O handler.
local ffi = require("ffi")
local x = ffi.load("libxcb.so.1")
ffi.cdef[[
typedef struct { uint32_t root, colormap, white, black, masks; uint16_t width, height; } nb_screen;
typedef struct { nb_screen *data; int rem, index; } nb_screens;
typedef struct { unsigned sequence; } nb_cookie;
void *xcb_connect(const char *, int *);
int xcb_connection_has_error(void *);
void xcb_disconnect(void *);
const void *xcb_get_setup(void *);
nb_screens xcb_setup_roots_iterator(const void *);
uint32_t xcb_generate_id(void *);
nb_cookie xcb_create_window_checked(void *, uint8_t, uint32_t, uint32_t, int16_t, int16_t,
    uint16_t, uint16_t, uint16_t, uint16_t, uint32_t, uint32_t, const void *);
nb_cookie xcb_map_window_checked(void *, uint32_t);
void *xcb_request_check(void *, nb_cookie);
void free(void *);
]]

return function()
    local c = ffi.gc(x.xcb_connect(":0", nil), x.xcb_disconnect)
    local function close()
        x.xcb_disconnect(ffi.gc(c, nil))
    end
    local function failed(cookie)
        local err = x.xcb_request_check(c, cookie)
        if err ~= nil then ffi.C.free(err); return true end
        return x.xcb_connection_has_error(c) ~= 0
    end
    if x.xcb_connection_has_error(c) ~= 0 then return close() end
    local screens = x.xcb_setup_roots_iterator(x.xcb_get_setup(c))
    if screens.rem < 1 then return close() end
    local s, id = screens.data, x.xcb_generate_id(c)
    -- InputOutput, CopyFromParent visual, CWOverrideRedirect (WM stopped).
    if failed(x.xcb_create_window_checked(c, 0, id, s.root, 0, 0, s.width, s.height,
        0, 1, 0, 512, ffi.new("uint32_t[1]", 1)))
        or failed(x.xcb_map_window_checked(c, id)) then return close() end
    return close
end
