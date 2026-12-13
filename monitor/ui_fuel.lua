-- monitor/ui_fuel.lua
-- Console 3 (3x1 horizontal monitor, ~57x10 at scale 0.5): Fuel Production & Storage.
-- 2-column layout: DEUTERIUM (tanks + Separators) | TRITIUM (tanks + SNAs + autonomy ETA).

local Protocol = require("common.protocol")
local Fmt = require("common.fmt")
local UI = require("common.ui_util")
local HMIBase = require("monitor.hmi_base")

local M = {
    name = "ui_fuel",
}

function M.render(win, state, _, nowMs)
    local w, h = win.getSize()
    local f = state.fuel
    local r = state.reactor
    local fAlive = state.watchdog:isAlive(Protocol.SUBSYSTEM.FUEL, nowMs)

    local sev = "OK"
    if not fAlive or not f then
        sev = "CRITICAL"
    elseif (f.deuteriumPct and f.deuteriumPct < 0.05) or (f.tritiumPct and f.tritiumPct < 0.05) then
        sev = "CRITICAL"
    elseif (f.deuteriumPct and f.deuteriumPct < 0.15) or (f.tritiumPct and f.tritiumPct < 0.15) then
        sev = "WARN"
    end

    -- Separate D & T burn each consume injectionRate / 2 per tick when ignited
    local burnEach = (r and r.ignited) and ((r.injectionRate or 0) / 2) or 0
    UI.drawHeader(win, "FUEL PRODUCTION & STORAGE", sev,
        burnEach > 0 and ("-" .. tostring(burnEach) .. " mB/t ea") or "IDLE")

    if not f or not fAlive then
        UI.writeAt(win, 2, 4, "WAITING FOR FACILITY RTU (FUEL)...", colors.yellow, colors.black)
        HMIBase.drawFooter(win, state, nowMs)
        return
    end

    local mid = math.floor(w / 2)
    local lw = mid - 2
    local rw = w - mid - 2
    UI.drawVLine(win, mid, 2, h - 1, "|", colors.gray, colors.black)

    -- Left Column: DEUTERIUM
    local dPct = f.deuteriumPct or 0
    UI.writeAt(win, 2, 2, UI.fit(string.format("DEUTERIUM (%d tank)", f.deuteriumTanks or 0), lw), colors.red, colors.black)
    HMIBase.drawBar(win, 2, 3, lw, dPct,
        dPct < 0.15 and colors.orange or colors.red, colors.gray)
    UI.writeAt(win, 2, 4, UI.fit(string.format("%s / %s (%s)",
        Fmt.mb(f.deuteriumAmount or 0), Fmt.mb(f.deuteriumCap or 0), Fmt.pct(dPct, 0)), lw),
        colors.white, colors.black)

    local dEta = burnEach > 0 and Fmt.etaSeconds(f.deuteriumAmount or 0, 0, -burnEach) or nil
    UI.writeAt(win, 2, 5, UI.fit("Autonomy: " .. (burnEach > 0 and Fmt.duration(dEta) or "STANDBY"), lw),
        colors.cyan, colors.black)

    local sep = f.separators or {}
    UI.writeAt(win, 2, 7, UI.fit(string.format("Separators: %d/%d ON",
        sep.active or 0, sep.count or 0), lw),
        (sep.active or 0) > 0 and colors.lime or colors.lightGray, colors.black)
    UI.writeAt(win, 2, 8, UI.fit("Heavy H2O: " .. Fmt.mb(sep.heavyWaterAmount or 0), lw),
        colors.lightBlue, colors.black)

    -- Right Column: TRITIUM (+ optional D-T)
    local rx = mid + 2
    local tPct = f.tritiumPct or 0
    UI.writeAt(win, rx, 2, UI.fit(string.format("TRITIUM (%d tank)", f.tritiumTanks or 0), rw), colors.lime, colors.black)
    HMIBase.drawBar(win, rx, 3, rw, tPct,
        tPct < 0.15 and colors.orange or colors.lime, colors.gray)
    UI.writeAt(win, rx, 4, UI.fit(string.format("%s / %s (%s)",
        Fmt.mb(f.tritiumAmount or 0), Fmt.mb(f.tritiumCap or 0), Fmt.pct(tPct, 0)), rw),
        colors.white, colors.black)

    local sna = f.snas or {}
    local netTrit = (sna.productionRate or 0) - burnEach
    local tEta = netTrit < 0 and Fmt.etaSeconds(f.tritiumAmount or 0, 0, netTrit) or nil
    local tEtaStr = (burnEach == 0) and "STANDBY" or (netTrit >= 0 and "SUSTAINED" or Fmt.duration(tEta))
    UI.writeAt(win, rx, 5, UI.fit("Autonomy: " .. tEtaStr, rw),
        netTrit < 0 and colors.yellow or colors.cyan, colors.black)

    if (f.dtTanks or 0) > 0 or (f.dtFuelAmount or 0) > 0 then
        UI.writeAt(win, rx, 7, UI.fit("D-T Premix: " .. Fmt.mb(f.dtFuelAmount or 0), rw), colors.purple, colors.black)
        UI.writeAt(win, rx, 8, UI.fit(string.format("SNAs:%d/%d +%s",
            sna.sunlit or 0, sna.count or 0, Fmt.mbRate(sna.productionRate or 0)), rw), colors.yellow, colors.black)
    else
        UI.writeAt(win, rx, 7, UI.fit(string.format("SNAs: %d/%d SUN (+%s)",
            sna.sunlit or 0, sna.count or 0, Fmt.mbRate(sna.productionRate or 0)), rw),
            (sna.sunlit or 0) > 0 and colors.yellow or colors.lightGray, colors.black)
        UI.writeAt(win, rx, 8, UI.fit("Lithium: " .. Fmt.mb(sna.lithiumAmount or 0), rw), colors.lightGray, colors.black)
    end

    HMIBase.drawFooter(win, state, nowMs)
end

function M.onAction()
    -- Fuel console is primarily read-only monitoring
end

if not ... then
    HMIBase.run(M)
end

return M
