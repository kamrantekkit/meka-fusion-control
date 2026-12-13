-- common/ui_util.lua
-- Reusable dark industrial / C2 UI palette, drawing helpers, progress bars, and touch hitboxes.

local M = {}

M.PALETTE = {
    bg = colors.black,
    headerBg = colors.gray,
    headerFg = colors.lime,
    border = colors.gray,
    text = colors.white,
    muted = colors.lightGray,
    accent = colors.lime,
    info = colors.cyan,
    warn = colors.yellow,
    caution = colors.orange,
    danger = colors.red,
    btnBg = colors.gray,
    btnFg = colors.white,
    btnActiveBg = colors.lime,
    btnActiveFg = colors.black,
    btnDangerBg = colors.red,
    btnDangerFg = colors.white,
    btnSafeBg = colors.green,
    btnSafeFg = colors.white,
}

function M.fit(str, len)
    str = tostring(str or "")
    if len <= 0 then return "" end
    if #str > len then
        if len <= 2 then return str:sub(1, len) end
        return str:sub(1, len - 1) .. "."
    end
    return str .. string.rep(" ", len - #str)
end

function M.writeAt(win, x, y, text, fg, bg)
    win.setCursorPos(x, y)
    if fg then win.setTextColor(fg) end
    if bg then win.setBackgroundColor(bg) end
    win.write(tostring(text or ""))
end

function M.fillRect(win, x1, y1, x2, y2, bg, ch, fg)
    if x2 < x1 or y2 < y1 then return end
    local line = string.rep(ch or " ", x2 - x1 + 1)
    win.setBackgroundColor(bg or M.PALETTE.bg)
    win.setTextColor(fg or M.PALETTE.text)
    for y = y1, y2 do
        win.setCursorPos(x1, y)
        win.write(line)
    end
end

function M.drawHLine(win, x1, x2, y, ch, fg, bg)
    if x2 < x1 then return end
    win.setCursorPos(x1, y)
    win.setTextColor(fg or M.PALETTE.border)
    win.setBackgroundColor(bg or M.PALETTE.bg)
    win.write(string.rep(ch or "-", x2 - x1 + 1))
end

function M.drawVLine(win, x, y1, y2, ch, fg, bg)
    win.setTextColor(fg or M.PALETTE.border)
    win.setBackgroundColor(bg or M.PALETTE.bg)
    local c = ch or "|"
    for y = y1, y2 do
        win.setCursorPos(x, y)
        win.write(c)
    end
end

--- Draw a top status header bar with severity badge ("OK" | "WARN" | "CRITICAL").
function M.drawHeader(win, title, severity, rightText)
    local w = win.getSize()
    M.fillRect(win, 1, 1, w, 1, M.PALETTE.headerBg, " ", M.PALETTE.headerFg)
    M.writeAt(win, 2, 1, title, M.PALETTE.headerFg, M.PALETTE.headerBg)

    local badge = " OK "
    local bBg, bFg = colors.green, colors.white
    if severity == "CRITICAL" then
        badge = " ! CRIT ! "
        bBg, bFg = colors.red, colors.white
    elseif severity == "WARN" then
        badge = " WARN "
        bBg, bFg = colors.yellow, colors.black
    end

    local rx = w - #badge + 1
    if rightText and #rightText > 0 then
        local tx = rx - #rightText - 2
        if tx > #title + 3 then
            M.writeAt(win, tx, 1, rightText, M.PALETTE.text, M.PALETTE.headerBg)
        end
    end
    M.writeAt(win, math.max(1, rx), 1, badge, bFg, bBg)
end

function M.drawButton(win, hitboxes, x, y, label, action, payload, fg, bg)
    local text = tostring(label)
    local x2 = x + #text - 1
    M.writeAt(win, x, y, text, fg or M.PALETTE.btnFg, bg or M.PALETTE.btnBg)
    if hitboxes then
        hitboxes:add(x, y, x2, y, action, payload)
    end
    return x2 + 1
end

--- Render a compact text progress/gauge bar, e.g. "[####....]"
function M.progressBar(ratio, width)
    width = width or 10
    local r = math.max(0, math.min(1, tonumber(ratio) or 0))
    local filled = math.floor(r * width + 0.5)
    return "[" .. string.rep("#", filled) .. string.rep(".", width - filled) .. "]"
end

M.Hitboxes = {}

function M.Hitboxes.new()
    local self = { list = {} }

    function self:clear()
        self.list = {}
    end

    function self:add(x1, y1, x2, y2, action, payload)
        table.insert(self.list, {
            x1 = x1, y1 = y1, x2 = x2, y2 = y2,
            action = action, payload = payload,
        })
    end

    function self:hit(x, y)
        for i = #self.list, 1, -1 do
            local h = self.list[i]
            if x >= h.x1 and x <= h.x2 and y >= h.y1 and y <= h.y2 then
                return h.action, h.payload
            end
        end
        return nil, nil
    end

    return self
end

return M
