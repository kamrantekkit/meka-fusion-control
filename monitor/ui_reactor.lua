-- monitor/ui_reactor.lua
-- Console 1 (2x2 monitor, ~39x26 at scale 0.5): Fusion Reactor Management.
-- Implements OFF -> [PREP LASER] -> charging bar -> [START REACTOR] -> ON controls.

local Protocol = require("common.protocol")
local Fmt = require("common.fmt")
local UI = require("common.ui_util")
local HMIBase = require("monitor.hmi_base")

local M = {
    name = "ui_reactor",
}

local function getLaserInfo(state)
    local l = state.laser
    local c = state.laser_cubes
    local r = state.reactor
    local readyJ = (l and l.laserReadyJoules) or Protocol.LASER_READY_JOULES
    local e = (l and l.laserEnergyJ) or (r and r.laserEnergyJ) or 0
    return {
        connected = (l and l.connected == true) or (r and r.laserConnected == true) or false,
        energyJ = e,
        readyJ = readyJ,
        pct = (l and l.laserPct) or math.min(1, e / readyJ),
        ready = (l and l.laserReady == true) or (r and r.laserReady == true) or false,
        prepping = (c and c.prepping == true) or (l and l.prepping == true) or (r and r.laserPrepping == true) or false,
        cubesEnabled = (c and c.cubesEnabled == true) or (l and l.cubesEnabled == true) or (r and r.laserCubesEnabled == true) or false,
        cubesCount = (c and c.energyCubesCount) or (l and l.energyCubesCount) or 0,
    }
end

function M.render(win, state, hitboxes, nowMs)
    local w, h = win.getSize()
    local r = state.reactor
    local l = getLaserInfo(state)
    local f = state.fuel
    local plcAlive = state.watchdog:isAlive(Protocol.SUBSYSTEM.REACTOR, nowMs)

    local sev = (not plcAlive) and "CRITICAL" or (r and r.severity or "WARN")
    local modeStr = (r and r.mode) or "--"
    UI.drawHeader(win, "REACTOR MGMT", sev, modeStr)

    if not r or not plcAlive then
        UI.writeAt(win, 2, 4, "WAITING FOR REACTOR PLC...", colors.yellow, colors.black)
        UI.writeAt(win, 2, 6, "Ensure reactor_plc is running", colors.lightGray, colors.black)
        UI.writeAt(win, 2, 7, "and modems / netKey match.", colors.lightGray, colors.black)
        HMIBase.drawFooter(win, state, nowMs)
        return
    end

    -- Row 3: Status banner
    local stateText, stateBg, stateFg = " OFFLINE ", colors.gray, colors.white
    if r.estop then
        stateText, stateBg, stateFg = " E-STOP ACTIVE ", colors.red, colors.white
    elseif r.ignited then
        stateText, stateBg, stateFg = " IGNITED ", colors.green, colors.white
    elseif r.igniteState == Protocol.IGNITE_STATE.FIRING or r.igniteState == Protocol.IGNITE_STATE.VERIFYING then
        stateText, stateBg, stateFg = " IGNITING... ", colors.orange, colors.black
    elseif l.ready then
        stateText, stateBg, stateFg = " READY TO START ", colors.lime, colors.black
    elseif l.prepping then
        stateText, stateBg, stateFg = " PREPPING LASER ", colors.yellow, colors.black
    end
    UI.writeAt(win, 2, 3, stateText, stateFg, stateBg)
    UI.writeAt(win, math.max(20, w - 12), 3,
        r.formed and "FORMED: YES" or "FORMED: NO ",
        r.formed and colors.lime or colors.red, colors.black)

    -- Rows 5-7: Core telemetry
    local p = state.power
    local steamRate = (p and p.turbine) and (p.turbine.lastSteamInputRate or p.turbine.flowRate or 0) or 0
    UI.writeAt(win, 2, 5, UI.fit("Plasma: " .. Fmt.temp(r.plasmaTemp), 19), colors.cyan, colors.black)
    UI.writeAt(win, 21, 5, UI.fit("Case: " .. Fmt.temp(r.caseTemp), w - 21), colors.orange, colors.black)

    if r.activeCooled or steamRate > 0 then
        UI.writeAt(win, 2, 6, UI.fit("Stm: " .. Fmt.mbRate(steamRate), 19), colors.white, colors.black)
    else
        UI.writeAt(win, 2, 6, UI.fit("Gen: " .. Fmt.joulesRateAsFE(r.productionJ), 19), colors.lime, colors.black)
    end
    UI.writeAt(win, 21, 6, UI.fit("Rate: " .. tostring(r.injectionRate or 0) .. " mB/t", w - 21), colors.white, colors.black)

    UI.writeAt(win, 2, 7, "Hohlraum:", colors.lightGray, colors.black)
    UI.writeAt(win, 12, 7, r.hohlraumReady and "LOADED" or "EMPTY ",
        r.hohlraumReady and colors.lime or colors.red, colors.black)
    UI.writeAt(win, 21, 7, "Cubes:", colors.lightGray, colors.black)
    UI.writeAt(win, 28, 7, l.cubesEnabled and "FLOWING" or "OFF    ",
        l.cubesEnabled and colors.yellow or colors.lightGray, colors.black)

    -- Rows 9-10: Final Laser Amplifier 400 MFE charge bar
    UI.writeAt(win, 2, 9, UI.fit(string.format("Laser: %s / 400 MFE (%s)",
        Fmt.joulesAsFE(l.energyJ), Fmt.pct(l.pct, 0)), w - 2),
        l.ready and colors.lime or colors.yellow, colors.black)
    HMIBase.drawBar(win, 2, 10, w - 3, l.pct, l.ready and colors.lime or colors.yellow, colors.gray)

    UI.drawHLine(win, 2, w - 1, 11, "-", colors.gray, colors.black)

    -- Rows 12-13: Dynamic Ignition / Prep / Stop Controls
    if not r.ignited then
        if l.ready then
            -- Prep complete (>= 400 MFE) -> START REACTOR button appears!
            local nextX = UI.drawButton(win, hitboxes, 2, 12, " [ START REACTOR ] ", "IGNITE", {}, colors.black, colors.lime)
            if r.estop then
                UI.drawButton(win, hitboxes, nextX + 1, 12, " [CLR ESTOP] ", "SHUTDOWN", {}, colors.white, colors.orange)
            end
        elseif l.prepping then
            UI.drawButton(win, hitboxes, 2, 12, " [ CANCEL PREP ] ", "PREP_STOP", {}, colors.black, colors.yellow)
            UI.writeAt(win, 21, 12, "CHARGING...", colors.yellow, colors.black)
        else
            UI.drawButton(win, hitboxes, 2, 12, " [  PREP LASER  ] ", "PREP_START", {}, colors.black, colors.cyan)
            UI.writeAt(win, 22, 12, "NEED 400 MFE", colors.lightGray, colors.black)
        end
    else
        local nextX = UI.drawButton(win, hitboxes, 2, 12, " [ STOP REACTOR ] ", "SHUTDOWN", {}, colors.white, colors.red)
        local modeBg = (r.mode == Protocol.MODE.AUTO) and colors.cyan or colors.gray
        local modeFg = (r.mode == Protocol.MODE.AUTO) and colors.black or colors.white
        UI.drawButton(win, hitboxes, nextX + 1, 12, " [MODE:" .. tostring(r.mode) .. "] ", "TOGGLE_MODE", {}, modeFg, modeBg)
    end

    if r.igniteMessage and r.igniteMessage ~= "" then
        UI.writeAt(win, 2, 14, UI.fit("Msg: " .. r.igniteMessage, w - 2), colors.lightGray, colors.black)
    end

    UI.drawHLine(win, 2, w - 1, 15, "-", colors.gray, colors.black)

    -- Rows 16-17: Injection Rate Controls
    UI.writeAt(win, 2, 16, string.format("INJECTION RATE: %2d mB/t (0-98)", r.injectionRate or 0), colors.white, colors.black)
    local bx = 2
    bx = UI.drawButton(win, hitboxes, bx, 17, " [-10] ", "RATE_DELTA", { delta = -10 }, colors.white, colors.gray) + 1
    bx = UI.drawButton(win, hitboxes, bx, 17, " [-2] ", "RATE_DELTA", { delta = -2 }, colors.white, colors.gray) + 1
    bx = UI.drawButton(win, hitboxes, bx, 17, " [+2] ", "RATE_DELTA", { delta = 2 }, colors.white, colors.gray) + 1
    bx = UI.drawButton(win, hitboxes, bx, 17, " [+10] ", "RATE_DELTA", { delta = 10 }, colors.white, colors.gray) + 1
    UI.drawButton(win, hitboxes, bx, 17, " [0] ", "RATE_SET", { rate = 0 }, colors.white, colors.red)

    UI.drawHLine(win, 2, w - 1, 18, "-", colors.gray, colors.black)

    -- Rows 19-24: Internal Fuel Buffers + Storage Summary
    local dRatio = (r.deuteriumCap and r.deuteriumCap > 0) and ((r.deuteriumAmount or 0) / r.deuteriumCap) or 0
    local tRatio = (r.tritiumCap and r.tritiumCap > 0) and ((r.tritiumAmount or 0) / r.tritiumCap) or 0
    local barW = math.max(8, w - 20)

    UI.writeAt(win, 2, 19, "CORE FUEL BUFFERS:", colors.lightGray, colors.black)
    UI.writeAt(win, 2, 20, UI.fit("Deut: " .. Fmt.mb(r.deuteriumAmount or 0), 17), colors.red, colors.black)
    HMIBase.drawBar(win, 19, 20, barW, dRatio, colors.red, colors.gray)

    UI.writeAt(win, 2, 21, UI.fit("Trit: " .. Fmt.mb(r.tritiumAmount or 0), 17), colors.lime, colors.black)
    HMIBase.drawBar(win, 19, 21, barW, tRatio, colors.lime, colors.gray)

    if r.waterCap and r.waterCap > 0 then
        UI.writeAt(win, 2, 22, UI.fit(string.format("H2O:%s STM:%s",
            Fmt.pct(r.waterPct or 0, 0), Fmt.pct(r.steamPct or 0, 0)), w - 2), colors.lightBlue, colors.black)
    elseif (r.dtFuelAmount or 0) > 0 then
        local dtRatio = (r.dtFuelCap and r.dtFuelCap > 0) and (r.dtFuelAmount / r.dtFuelCap) or 0
        UI.writeAt(win, 2, 22, UI.fit("D-T:  " .. Fmt.mb(r.dtFuelAmount), 17), colors.purple, colors.black)
        HMIBase.drawBar(win, 19, 22, barW, dtRatio, colors.purple, colors.gray)
    elseif f then
        UI.writeAt(win, 2, 22, UI.fit(string.format("Tanks D:%s T:%s",
            Fmt.pct(f.deuteriumPct, 0), Fmt.pct(f.tritiumPct, 0)), w - 2), colors.lightGray, colors.black)
    end

    if h >= 24 then
        UI.drawButton(win, hitboxes, 2, h - 2, " [ EMERGENCY STOP ] ", "ESTOP", {}, colors.white, colors.red)
    end

    HMIBase.drawFooter(win, state, nowMs)
end

function M.onAction(action, payload, state, sendCmd)
    local r = state.reactor
    if action == "PREP_START" then
        sendCmd(Protocol.CMD.PREP_LASER, { active = true })
    elseif action == "PREP_STOP" then
        sendCmd(Protocol.CMD.PREP_LASER, { active = false })
    elseif action == "IGNITE" then
        sendCmd(Protocol.CMD.IGNITE, {})
    elseif action == "SHUTDOWN" then
        sendCmd(Protocol.CMD.SHUTDOWN, {})
    elseif action == "ESTOP" then
        sendCmd(Protocol.CMD.EMERGENCY_STOP, {})
    elseif action == "TOGGLE_MODE" then
        local nextMode = (r and r.mode == Protocol.MODE.AUTO) and Protocol.MODE.MANUAL or Protocol.MODE.AUTO
        sendCmd(Protocol.CMD.SET_MODE, { mode = nextMode })
    elseif action == "RATE_DELTA" then
        local cur = (r and r.injectionRate) or 0
        local target = Protocol.clampInjectionRate(cur + (payload.delta or 0))
        sendCmd(Protocol.CMD.SET_INJECTION_RATE, { rate = target })
    elseif action == "RATE_SET" then
        sendCmd(Protocol.CMD.SET_INJECTION_RATE, { rate = Protocol.clampInjectionRate(payload.rate or 0) })
    end
end

if not ... then
    HMIBase.run(M)
end

return M
