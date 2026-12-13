-- monitor/ui_overview.lua
-- Console 4 (2x2 monitor, ~39x26 at scale 0.5): Overall Facility Status & Master C2.
-- Displays KPIs for Reactor/Laser/Power/Fuel, a SCADA Annunciator Grid, and guarded MASTER E-STOP.

local Protocol = require("common.protocol")
local Fmt = require("common.fmt")
local UI = require("common.ui_util")
local HMIBase = require("monitor.hmi_base")

local M = {
    name = "ui_overview",
}

local function drawTile(win, x, y, width, label, active, activeBg, activeFg)
    local bg = active and activeBg or colors.gray
    local fg = active and activeFg or colors.lightGray
    UI.writeAt(win, x, y, UI.fit(" " .. label, width), fg, bg)
end

function M.render(win, state, hitboxes, nowMs)
    local w, h = win.getSize()
    local r = state.reactor
    local l = state.laser
    local c = state.laser_cubes
    local p = state.power
    local f = state.fuel
    local wd = state.watchdog

    local plcOk = wd:isAlive(Protocol.SUBSYSTEM.REACTOR, nowMs)
    local lsrOk = wd:isAlive(Protocol.SUBSYSTEM.LASER, nowMs)
    local cubOk = wd:isAlive(Protocol.SUBSYSTEM.LASER_CUBES, nowMs)
    local pwrOk = wd:isAlive(Protocol.SUBSYSTEM.POWER, nowMs)
    local fulOk = wd:isAlive(Protocol.SUBSYSTEM.FUEL, nowMs)

    local alarms = (r and r.alarms) or {}
    local sev = (r and r.severity) or "OK"
    if not plcOk or not pwrOk or not fulOk then
        sev = (sev == "CRITICAL") and "CRITICAL" or "WARN"
    end
    if r and r.estop then sev = "CRITICAL" end

    UI.drawHeader(win, "FACILITY C2 OVERVIEW", sev, (r and r.mode) or "--")

    -- Rows 3-11: Facility KPI Summary
    local rState = "OFFLINE"
    local rCol = colors.lightGray
    if r and plcOk then
        if r.estop then rState, rCol = "E-STOP", colors.red
        elseif r.ignited then rState, rCol = "IGNITED", colors.lime
        elseif (l and l.laserReady) or r.laserReady then rState, rCol = "READY", colors.lime
        elseif (c and c.prepping) or (l and l.prepping) or r.laserPrepping then rState, rCol = "PREPPING", colors.yellow
        end
    end
    UI.writeAt(win, 2, 3, "REACTOR:", colors.lightGray, colors.black)
    UI.writeAt(win, 11, 3, UI.fit(rState, 10), rCol, colors.black)
    UI.writeAt(win, 22, 3, UI.fit("Rate:" .. tostring(r and r.injectionRate or 0) .. "mB/t", w - 22), colors.white, colors.black)

    local lEnergy = (l and l.laserEnergyJ) or (r and r.laserEnergyJ) or 0
    UI.writeAt(win, 2, 4, UI.fit("Plasma: " .. Fmt.temp(r and r.plasmaTemp or 0), 19), colors.cyan, colors.black)
    UI.writeAt(win, 21, 4, UI.fit("Lsr:" .. Fmt.joulesAsFE(lEnergy), w - 21), colors.yellow, colors.black)

    UI.drawHLine(win, 2, w - 1, 5, "-", colors.gray, colors.black)

    -- Power KPI
    local turbGen = (p and p.turbine) and p.turbine.productionJ or 0
    local matPct = (p and p.matrix) and p.matrix.filledPct or 0
    local matNet = (p and p.matrix) and p.matrix.netJ or 0
    UI.writeAt(win, 2, 6, UI.fit("TURB: " .. Fmt.joulesRateAsFE(turbGen), 20), colors.lime, colors.black)
    UI.writeAt(win, 22, 6, UI.fit("NET:" .. Fmt.joulesRateAsFE(matNet, { signed = true }), w - 22),
        matNet >= 0 and colors.lime or colors.orange, colors.black)
    UI.writeAt(win, 2, 7, "BATT: " .. Fmt.pct(matPct, 1), colors.white, colors.black)
    HMIBase.drawBar(win, 14, 7, w - 15, matPct,
        matPct >= 0.90 and colors.cyan or (matPct <= 0.15 and colors.red or colors.lime), colors.gray)

    UI.drawHLine(win, 2, w - 1, 8, "-", colors.gray, colors.black)

    -- Fuel KPI
    local dPct = (f and f.deuteriumPct) or 0
    local tPct = (f and f.tritiumPct) or 0
    UI.writeAt(win, 2, 9, "DEUT: " .. Fmt.pct(dPct, 0), colors.red, colors.black)
    HMIBase.drawBar(win, 12, 9, math.floor((w - 14) / 2), dPct, colors.red, colors.gray)
    local tx = 13 + math.floor((w - 14) / 2)
    UI.writeAt(win, tx, 9, "TRIT:" .. Fmt.pct(tPct, 0), colors.lime, colors.black)

    local burnEach = (r and r.ignited) and ((r.injectionRate or 0) / 2) or 0
    local tEta = (burnEach > 0 and f) and Fmt.etaSeconds(f.tritiumAmount or 0, 0, -burnEach) or nil
    UI.writeAt(win, 2, 10, UI.fit("Tritium Autonomy: " .. (burnEach > 0 and Fmt.duration(tEta) or "STANDBY"), w - 2),
        colors.cyan, colors.black)

    UI.drawHLine(win, 2, w - 1, 11, "-", colors.gray, colors.black)

    -- Rows 12-19: SCADA Annunciator Grid (3 columns x 4 rows)
    UI.writeAt(win, 2, 12, "ANNUNCIATOR PANEL", colors.lightGray, colors.black)
    local tw = math.floor((w - 4) / 3)
    local c1, c2, c3 = 2, 2 + tw + 1, 2 + (tw + 1) * 2

    local lReady = (l and l.laserReady) or (r and r.laserReady) or false
    local hohlOk = r and r.hohlraumReady == true

    drawTile(win, c1, 14, tw, "IGNITED", r and r.ignited, colors.green, colors.white)
    drawTile(win, c2, 14, tw, "LSR RDY", lReady, colors.lime, colors.black)
    drawTile(win, c3, 14, tw, "HOHLRAUM", hohlOk, colors.green, colors.white)

    drawTile(win, c1, 15, tw, "LOW DEUT", alarms[Protocol.ALARM.LOW_DEUTERIUM], colors.orange, colors.black)
    drawTile(win, c2, 15, tw, "LOW TRIT", alarms[Protocol.ALARM.LOW_TRITIUM], colors.red, colors.white)
    drawTile(win, c3, 15, tw, "BATT FULL", alarms[Protocol.ALARM.BATTERY_FULL], colors.cyan, colors.black)

    drawTile(win, c1, 16, tw, "BLR H2O", alarms[Protocol.ALARM.BOILER_WATER_LOW], colors.orange, colors.black)
    drawTile(win, c2, 16, tw, "BLR STM", alarms[Protocol.ALARM.BOILER_STEAM_FULL], colors.orange, colors.black)
    drawTile(win, c3, 16, tw, "TURB MAX", alarms[Protocol.ALARM.TURBINE_MAX], colors.yellow, colors.black)

    drawTile(win, c1, 18, tw, "PLC LINK", plcOk, colors.green, colors.white)
    drawTile(win, c2, 18, tw, "LSR/CUB", lsrOk and cubOk, colors.green, colors.white)
    drawTile(win, c3, 18, tw, "RTU LINK", pwrOk and fulOk, colors.green, colors.white)

    UI.drawHLine(win, 2, w - 1, 20, "-", colors.gray, colors.black)

    -- Rows 21-23: Global Controls (Mode + 2-tap guarded MASTER E-STOP)
    local modeBg = (r and r.mode == Protocol.MODE.AUTO) and colors.cyan or colors.gray
    local modeFg = (r and r.mode == Protocol.MODE.AUTO) and colors.black or colors.white
    local nextX = UI.drawButton(win, hitboxes, 2, 22, " [MODE:" .. tostring(r and r.mode or "--") .. "] ",
        "TOGGLE_MODE", {}, modeFg, modeBg)

    local confirming = (nowMs or 0) < (state.confirmEstopUntil or 0)
    if confirming then
        UI.drawButton(win, hitboxes, nextX + 1, 22, " [CONFIRM ESTOP!] ", "ESTOP_CONFIRM", {}, colors.black, colors.yellow)
    else
        UI.drawButton(win, hitboxes, nextX + 1, 22, " [ MASTER E-STOP ] ", "ESTOP_ARM", {}, colors.white, colors.red)
    end

    HMIBase.drawFooter(win, state, nowMs)
end

function M.onAction(action, _, state, sendCmd, nowMs)
    local r = state.reactor
    if action == "TOGGLE_MODE" then
        local nextMode = (r and r.mode == Protocol.MODE.AUTO) and Protocol.MODE.MANUAL or Protocol.MODE.AUTO
        sendCmd(Protocol.CMD.SET_MODE, { mode = nextMode })
    elseif action == "ESTOP_ARM" then
        state.confirmEstopUntil = (nowMs or 0) + 4000
        state.toastOk = false
        state.toast = "Tap CONFIRM ESTOP within 4s!"
        state.toastTs = nowMs or 0
    elseif action == "ESTOP_CONFIRM" then
        state.confirmEstopUntil = 0
        sendCmd(Protocol.CMD.EMERGENCY_STOP, {})
    end
end

if not ... then
    HMIBase.run(M)
end

return M
