-- monitor/ui_power.lua
-- Console 2 (3x1 horizontal monitor, ~57x10 at scale 0.5): Power Management.
-- 3-column energy-flow layout: BOILER -> TURBINE -> INDUCTION MATRIX.

local Protocol = require("common.protocol")
local Fmt = require("common.fmt")
local UI = require("common.ui_util")
local HMIBase = require("monitor.hmi_base")

local M = {
    name = "ui_power",
}

function M.render(win, state, hitboxes, nowMs)
    local w, h = win.getSize()
    local p = state.power
    local r = state.reactor
    local pAlive = state.watchdog:isAlive(Protocol.SUBSYSTEM.POWER, nowMs)
    local hasBoiler = p and p.boiler and p.boiler.connected == true

    local sev = "OK"
    if not pAlive or not p then
        sev = "CRITICAL"
    elseif hasBoiler and p.boiler.formed and ((p.boiler.waterPct or 1) < 0.25 or (p.boiler.steamPct or 0) >= 0.90) then
        sev = "WARN"
    elseif (not hasBoiler) and r and r.activeCooled and ((r.waterPct or 1) < 0.25 or (r.steamPct or 0) >= 0.90) then
        sev = "WARN"
    end

    local genText = (p and p.turbine) and Fmt.joulesRateAsFE(p.turbine.productionJ) or "--"
    local title = hasBoiler and "POWER: BOILER -> TURBINE -> MATRIX" or "POWER: REACTOR -> TURBINE -> MATRIX"
    UI.drawHeader(win, title, sev, genText)

    if not p or not pAlive then
        UI.writeAt(win, 2, 4, "WAITING FOR FACILITY RTU (POWER)...", colors.yellow, colors.black)
        HMIBase.drawFooter(win, state, nowMs)
        return
    end

    local c1 = math.floor(w / 3)
    local c2 = math.floor((w * 2) / 3)
    local bW = c1 - 2
    local tW = c2 - c1 - 2
    local mW = w - c2 - 2

    UI.drawVLine(win, c1, 2, h - 1, "|", colors.gray, colors.black)
    UI.drawVLine(win, c2, 2, h - 1, "|", colors.gray, colors.black)

    -- Column 1: THERMOELECTRIC BOILER (if present) OR DIRECT WATER-COOLED REACTOR STEAM
    local t = p.turbine or {}
    if hasBoiler then
        local b = p.boiler or {}
        UI.writeAt(win, 2, 2, UI.fit("BOILER " .. (b.formed and "[OK]" or "[OFF]"), bW),
            b.formed and colors.orange or colors.red, colors.black)
        UI.writeAt(win, 2, 3, UI.fit("T:" .. Fmt.temp(b.temp or 0), bW), colors.white, colors.black)
        UI.writeAt(win, 2, 4, UI.fit("B:" .. Fmt.mbRate(b.boilRate or 0), bW), colors.cyan, colors.black)
        UI.writeAt(win, 2, 5, UI.fit("H2O " .. Fmt.pct(b.waterPct or 0, 0), bW), colors.lightBlue, colors.black)
        HMIBase.drawBar(win, 2, 6, bW, b.waterPct or 0,
            (b.waterPct or 0) < 0.25 and colors.red or colors.blue, colors.gray)
        UI.writeAt(win, 2, 7, UI.fit("STM " .. Fmt.pct(b.steamPct or 0, 0), bW), colors.lightGray, colors.black)
        HMIBase.drawBar(win, 2, 8, bW, b.steamPct or 0,
            (b.steamPct or 0) >= 0.90 and colors.orange or colors.white, colors.gray)
    else
        local steamRate = t.lastSteamInputRate or t.flowRate or 0
        local rFormed = r and r.formed
        local wPct = (r and r.waterPct) or 0
        local sPct = (r and r.steamPct) or 0
        UI.writeAt(win, 2, 2, UI.fit("REACTOR " .. (r and r.ignited and "[ON]" or "[OFF]"), bW),
            (r and r.ignited) and colors.lime or (rFormed and colors.yellow or colors.red), colors.black)
        UI.writeAt(win, 2, 3, UI.fit("S:" .. Fmt.mbRate(steamRate), bW), colors.white, colors.black)
        UI.writeAt(win, 2, 4, UI.fit("Inj:" .. tostring(r and r.injectionRate or 0) .. " mB/t", bW), colors.cyan, colors.black)
        UI.writeAt(win, 2, 5, UI.fit("H2O " .. Fmt.pct(wPct, 0), bW), colors.lightBlue, colors.black)
        HMIBase.drawBar(win, 2, 6, bW, wPct,
            wPct < 0.25 and colors.red or colors.blue, colors.gray)
        UI.writeAt(win, 2, 7, UI.fit("STM " .. Fmt.pct(sPct, 0), bW), colors.lightGray, colors.black)
        HMIBase.drawBar(win, 2, 8, bW, sPct,
            sPct >= 0.90 and colors.orange or colors.white, colors.gray)
    end

    -- Column 2: INDUSTRIAL TURBINE
    local tx = c1 + 2
    UI.writeAt(win, tx, 2, UI.fit(string.format("TURBINE (x%d)", t.count or 0), tW),
        t.formed and colors.lime or colors.red, colors.black)
    UI.writeAt(win, tx, 3, UI.fit(Fmt.joulesRateAsFE(t.productionJ or 0), tW), colors.lime, colors.black)
    UI.writeAt(win, tx, 4, UI.fit("F:" .. Fmt.mbRate(t.flowRate or 0), tW), colors.cyan, colors.black)
    local flowRatio = (t.maxFlowRate and t.maxFlowRate > 0) and ((t.flowRate or 0) / t.maxFlowRate) or 0
    HMIBase.drawBar(win, tx, 5, tW, flowRatio,
        flowRatio >= 0.95 and colors.orange or colors.cyan, colors.gray)
    UI.writeAt(win, tx, 6, UI.fit("Dump:" .. tostring(t.dumpMode or "IDLE"), tW), colors.lightGray, colors.black)

    -- Dump mode touch buttons
    local dm = t.dumpMode or Protocol.DUMP_MODE.IDLE
    local bx = tx
    bx = UI.drawButton(win, hitboxes, bx, 8, "IDL", "DUMP", { mode = Protocol.DUMP_MODE.IDLE },
        dm == Protocol.DUMP_MODE.IDLE and colors.black or colors.white,
        dm == Protocol.DUMP_MODE.IDLE and colors.lime or colors.gray) + 1
    bx = UI.drawButton(win, hitboxes, bx, 8, "EXC", "DUMP", { mode = Protocol.DUMP_MODE.DUMPING_EXCESS },
        dm == Protocol.DUMP_MODE.DUMPING_EXCESS and colors.black or colors.white,
        dm == Protocol.DUMP_MODE.DUMPING_EXCESS and colors.yellow or colors.gray) + 1
    UI.drawButton(win, hitboxes, bx, 8, "DMP", "DUMP", { mode = Protocol.DUMP_MODE.DUMPING },
        dm == Protocol.DUMP_MODE.DUMPING and colors.white or colors.lightGray,
        dm == Protocol.DUMP_MODE.DUMPING and colors.red or colors.gray)

    -- Column 3: INDUCTION MATRIX (BATTERY)
    local m = p.matrix or {}
    local mx = c2 + 2
    local mPct = m.filledPct or 0
    UI.writeAt(win, mx, 2, UI.fit("MATRIX " .. Fmt.pct(mPct, 1), mW),
        m.formed and colors.lime or colors.red, colors.black)
    HMIBase.drawBar(win, mx, 3, mW, mPct,
        mPct >= 0.90 and colors.cyan or (mPct <= 0.15 and colors.red or colors.lime), colors.gray)
    UI.writeAt(win, mx, 4, UI.fit("E:" .. Fmt.joulesAsFE(m.energyJ or 0), mW), colors.white, colors.black)
    local netJ = m.netJ or 0
    UI.writeAt(win, mx, 5, UI.fit("N:" .. Fmt.joulesRateAsFE(netJ, { signed = true }), mW),
        netJ >= 0 and colors.lime or colors.orange, colors.black)
    UI.writeAt(win, mx, 6, UI.fit("I:" .. Fmt.joulesRateAsFE(m.lastInputJ or 0), mW), colors.lightGray, colors.black)
    UI.writeAt(win, mx, 7, UI.fit("O:" .. Fmt.joulesRateAsFE(m.lastOutputJ or 0), mW), colors.lightGray, colors.black)

    local etaSec = nil
    local etaLbl = "ETA:"
    if netJ > 0 then
        etaSec = Fmt.etaSeconds(m.energyJ or 0, m.maxEnergyJ or 0, netJ)
        etaLbl = "Full:"
    elseif netJ < 0 then
        etaSec = Fmt.etaSeconds(m.energyJ or 0, 0, netJ)
        etaLbl = "Empt:"
    end
    UI.writeAt(win, mx, 8, UI.fit(etaLbl .. Fmt.duration(etaSec), mW), colors.cyan, colors.black)

    HMIBase.drawFooter(win, state, nowMs)
end

function M.onAction(action, payload, _, sendCmd)
    if action == "DUMP" and payload and payload.mode then
        sendCmd(Protocol.CMD.SET_TURBINE_DUMP_MODE, { mode = payload.mode })
    end
end

if not ... then
    HMIBase.run(M)
end

return M
