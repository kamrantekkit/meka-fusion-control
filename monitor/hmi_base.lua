-- monitor/hmi_base.lua
-- Shared double-buffered SCADA HMI framework for the 4 Control Center consoles.
-- Handles monitor setup (textScale 0.5), signed Rednet telemetry caching,
-- subsystem Watchdog staleness, CMD_ACK toast feedback, and touch dispatch.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local UI = require("common.ui_util")

local M = {}

local DEFAULT_CFG = {
    netKey = "",
    textScale = 0.5,
    monitorSide = "",
    watchdogTimeoutMs = 5000,
    refreshSec = 0.5,
}

--- Draw a colored SCADA fill bar using background colors.
function M.drawBar(win, x, y, width, ratio, fillColor, emptyColor)
    if width <= 0 then return end
    local r = math.max(0, math.min(1, tonumber(ratio) or 0))
    local filled = math.floor(r * width + 0.5)
    local empty = width - filled
    win.setCursorPos(x, y)
    if filled > 0 then
        win.setBackgroundColor(fillColor or colors.lime)
        win.write(string.rep(" ", filled))
    end
    if empty > 0 then
        win.setBackgroundColor(emptyColor or colors.gray)
        win.write(string.rep(" ", empty))
    end
    win.setBackgroundColor(UI.PALETTE.bg)
end

--- Draw a compact bottom toast / status line if present.
function M.drawFooter(win, state, nowMs)
    local w, h = win.getSize()
    nowMs = nowMs or (os and os.epoch and os.epoch("utc") or 0)
    local text = ""
    local fg = UI.PALETTE.muted
    local bg = colors.black

    if state.toast and state.toast ~= "" and (nowMs - (state.toastTs or 0)) < 6000 then
        text = " " .. state.toast
        fg = state.toastOk and colors.lime or colors.red
        bg = colors.gray
    else
        local wd = state.watchdog
        local rOk = wd and wd:isAlive(Protocol.SUBSYSTEM.REACTOR, nowMs)
        local lOk = wd and wd:isAlive(Protocol.SUBSYSTEM.LASER, nowMs)
        local cOk = wd and wd:isAlive(Protocol.SUBSYSTEM.LASER_CUBES, nowMs)
        local pOk = wd and wd:isAlive(Protocol.SUBSYSTEM.POWER, nowMs)
        local fOk = wd and wd:isAlive(Protocol.SUBSYSTEM.FUEL, nowMs)
        text = string.format(" PLC:%s AMP:%s CUB:%s PWR:%s FUL:%s",
            rOk and "OK" or "--",
            lOk and "OK" or "--",
            cOk and "OK" or "--",
            pOk and "OK" or "--",
            fOk and "OK" or "--")
        bg = colors.black
    end

    UI.fillRect(win, 1, h, w, h, bg, " ", fg)
    UI.writeAt(win, 1, h, UI.fit(text, w), fg, bg)
end

function M.newState(timeoutMs)
    return {
        reactor = nil,
        laser = nil,
        laser_cubes = nil,
        power = nil,
        fuel = nil,
        powerNodes = {},
        fuelNodes = {},
        watchdog = Net.Watchdog.new(timeoutMs or 5000),
        toast = "",
        toastTs = 0,
        toastOk = true,
        confirmEstopUntil = 0,
    }
end

local function refreshMergedRTUs(state, nowMs)
    local livePower = {}
    local anyPower = false
    for id, data in pairs(state.powerNodes) do
        if state.watchdog:isAlive("power:" .. id, nowMs) then
            livePower[id] = data
            anyPower = true
        end
    end
    state.power = anyPower and Protocol.mergePower(livePower) or nil

    local liveFuel = {}
    local anyFuel = false
    for id, data in pairs(state.fuelNodes) do
        if state.watchdog:isAlive("fuel:" .. id, nowMs) then
            liveFuel[id] = data
            anyFuel = true
        end
    end
    state.fuel = anyFuel and Protocol.mergeFuel(liveFuel) or nil
end

local function findMonitor(preferredSide)
    if preferredSide and preferredSide ~= "" then
        local m = peripheral.wrap(preferredSide)
        if m then return preferredSide, m end
    end
    local side = peripheral.find and nil or nil
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, "monitor") then
            return name, peripheral.wrap(name)
        end
    end
    return side, nil
end

--- Run a Control Center HMI view module ({ name, render(win, state, hitboxes, nowMs), onAction(action, payload, state, sendCmd, nowMs) }).
function M.run(view)
    local cfgPath = (view.name or "hmi") .. ".json"
    local cfg = Config.loadOrCreate(cfgPath, DEFAULT_CFG)
    Net.configureSecret(cfg.netKey)
    Net.openAllModems()

    local monName, mon = findMonitor(cfg.monitorSide)
    local surface = mon or term.current()
    if mon and mon.setTextScale then
        pcall(mon.setTextScale, cfg.textScale)
    end

    local w, h = surface.getSize()
    local win = window.create(surface, 1, 1, w, h, false)
    local hitboxes = UI.Hitboxes.new()
    local state = M.newState(cfg.watchdogTimeoutMs)
    local dirty = true

    local function sendCmd(cmd, args, targetId)
        local pkt = Protocol.makeCmd(cmd, args or {}, targetId)
        local ok, err = Net.broadcast(pkt)
        state.toastTs = os.epoch("utc")
        if ok then
            state.toastOk = true
            state.toast = "Sent: " .. tostring(cmd)
        else
            state.toastOk = false
            state.toast = "Send failed: " .. tostring(err)
        end
        dirty = true
        return ok
    end

    local function redraw()
        local nw, nh = surface.getSize()
        if nw ~= w or nh ~= h then
            w, h = nw, nh
            win.reposition(1, 1, w, h)
        end
        local nowMs = os.epoch("utc")
        refreshMergedRTUs(state, nowMs)
        hitboxes:clear()
        win.setVisible(false)
        UI.fillRect(win, 1, 1, w, h, UI.PALETTE.bg, " ", UI.PALETTE.text)
        view.render(win, state, hitboxes, nowMs)
        win.setVisible(true)
        dirty = false
    end

    -- Request fresh telemetry on startup
    Net.broadcast(Protocol.makeCmd(Protocol.CMD.REQUEST_STATUS, {}))
    redraw()

    local function netLoop()
        while true do
            local senderId, pkt = Net.receive(1.0)
            if senderId and pkt then
                if pkt.type == Protocol.MSG.TELEMETRY then
                    local sub = pkt.data.subsystem or pkt.data.groupId
                    if sub == Protocol.SUBSYSTEM.REACTOR then
                        state.reactor = pkt.data.metrics
                        state.watchdog:touch(sub)
                        dirty = true
                    elseif sub == Protocol.SUBSYSTEM.LASER then
                        state.laser = pkt.data.metrics
                        state.watchdog:touch(sub)
                        dirty = true
                    elseif sub == Protocol.SUBSYSTEM.LASER_CUBES then
                        state.laser_cubes = pkt.data.metrics
                        state.watchdog:touch(sub)
                        dirty = true
                    elseif sub == Protocol.SUBSYSTEM.POWER then
                        local nid = tostring(pkt.data.nodeId or senderId)
                        state.powerNodes[nid] = pkt.data.metrics
                        state.watchdog:touch("power:" .. nid)
                        state.watchdog:touch(sub)
                        dirty = true
                    elseif sub == Protocol.SUBSYSTEM.FUEL then
                        local nid = tostring(pkt.data.nodeId or senderId)
                        state.fuelNodes[nid] = pkt.data.metrics
                        state.watchdog:touch("fuel:" .. nid)
                        state.watchdog:touch(sub)
                        dirty = true
                    end
                elseif pkt.type == Protocol.MSG.CMD_ACK then
                    state.toastOk = pkt.data.ok == true
                    state.toast = tostring(pkt.data.message or (state.toastOk and "OK" or "ERR"))
                    state.toastTs = os.epoch("utc")
                    dirty = true
                end
            end
        end
    end

    local function touchLoop()
        while true do
            local ev, p1, x, y = os.pullEvent()
            local isMatch = (ev == "monitor_touch" and (not monName or p1 == monName))
                or (ev == "mouse_click" and not mon)
            if isMatch and x and y then
                local action, payload = hitboxes:hit(x, y)
                if action and view.onAction then
                    view.onAction(action, payload, state, sendCmd, os.epoch("utc"))
                    dirty = true
                end
            elseif ev == "monitor_resize" then
                dirty = true
            end
        end
    end

    local function renderLoop()
        while true do
            if dirty then
                redraw()
            end
            sleep(cfg.refreshSec)
            dirty = true -- Periodic refresh for watchdog & toast expiry
        end
    end

    local ok, err = pcall(parallel.waitForAny, netLoop, touchLoop, renderLoop)
    if not ok and err ~= "Terminated" then
        printError("HMI stopped: " .. tostring(err))
    end
end

return M
