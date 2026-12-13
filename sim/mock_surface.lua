-- sim/mock_surface.lua
-- Headless mock monitor/terminal surface compatible with CC: Tweaked `window.create()`.

local M = {}

function M.new(w, h)
    local cx, cy = 1, 1
    local fg, bg = colors.white, colors.black
    local dev = {}

    function dev.getSize() return w, h end
    function dev.setCursorPos(x, y) cx, cy = x, y end
    function dev.getCursorPos() return cx, cy end
    function dev.setTextColor(c) fg = c end
    function dev.getTextColor() return fg end
    function dev.setTextColour(c) fg = c end
    function dev.getTextColour() return fg end
    function dev.setBackgroundColor(c) bg = c end
    function dev.getBackgroundColor() return bg end
    function dev.setBackgroundColour(c) bg = c end
    function dev.getBackgroundColour() return bg end
    function dev.isColor() return true end
    function dev.isColour() return true end
    function dev.clear() end
    function dev.clearLine() end
    function dev.write(_) end
    function dev.blit(_, _, _) end
    function dev.scroll(_) end
    function dev.setCursorBlink(_) end
    function dev.getCursorBlink() return false end
    function dev.setPaletteColor(...) end
    function dev.setPaletteColour(...) end
    function dev.getPaletteColor(_) return 1, 1, 1 end
    function dev.getPaletteColour(_) return 1, 1, 1 end

    return dev
end

return M
