-- controller/reactor_plc.lua
-- Field PLC entrypoint for the Mekanism Fusion Reactor + Final Laser Amplifier.
-- Runs fast local safety/ignition/auto-load loop + signed Rednet CMD & telemetry listener.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local Fmt = require("common.fmt")
local ReactorLogic = require("controller.reactor_logic")
local ReactorHW = require("controller.reactor_hw")

local CONFIG_PATH = "reactor_plc.json"

local DEFAULT_CONFIG = {
    nodeId = "reactor_plc",
    netKey = "",
    pollIntervalSec = 0.5,
    rtuTimeoutMs = 5000,
    reactorPeripheral = "",   -- Leave empty to auto-discover fusionReactorLogicAdapter
    laserPeripheral = "",     -- Set exact name if >1 laserAmplifier is on the same cable
    relayPeripheral = "",     -- Optional redstone_relay
    fireViaRelay = false,     -- false = direct laser.setRedstoneMode("DISABLED"/"HIGH")
    laserRelaySide = "back",
    fuelCutRelaySide = "",    -- Optional side for physical fuel cut on E-STOP
    logic = ReactorLogic.DEFAULT_CFG,
}

local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
local hasSecret, secretSource = Net.configureSecret(cfg.netKey)
local modems = Net.openAllModems()

local hw = ReactorHW.new({
    reactorPeripheral = cfg.reactorPeripheral,
    laserPeripheral = cfg.laserPeripheral,
    relayPeripheral = cfg.relayPeripheral,
    fireViaRelay = cfg.fireViaRelay,
    laserRelaySide = cfg.laserRelaySide,
    fuelCutRelaySide = cfg.fuelCutRelaySide,
    laserReadyJoules = cfg.logic.laserReadyJoules,
})

local found = hw:discover()
hw:initLaserSafety()
hw:applySafeState(true) -- Hold laser safely on boot without extinguishing an already-lit reactor

local logic = ReactorLogic.new(cfg.logic)
local rtuWatchdog = Net.Watchdog.new(cfg.rtuTimeoutMs)
local powerNodes = {}
local fuelNodes = {}
local latestLaser = nil
local lastMetrics = nil
local wasFiringRemoteLaser = false

local function getLiveMerged(nodeMap, prefix, mergeFn, nowMs)
    local live = {}
    local any = false
    for id, data in pairs(nodeMap) do
        if rtuWatchdog:isAlive(prefix .. id, nowMs) then
            live[id] = data
            any = true
        end
    end
    if not any then return nil end
    return mergeFn(live)
end

local function renderConsole(metrics, status)
    term.setBackgroundColor(colors.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColor(colors.lime)
    print(string.format("=== REACTOR PLC [%s] ===", cfg.nodeId))
    term.setTextColor(colors.lightGray)
    print(string.format("Modems: %d | Auth: %s | Laser: %s",
        #modems, hasSecret and secretSource or "OPEN", tostring(found.laser or "NONE")))
    print(string.rep("-", 40))

    if not metrics then
        term.setTextColor(colors.yellow)
        print("Waiting for first hardware poll...")
        return
    end

    term.setTextColor(metrics.ignited and colors.lime or colors.orange)
    print(string.format("State: %-10s | Mode: %-6s | Sev: %s",
        status.igniteState, status.mode, status.severity))
    term.setTextColor(colors.white)
    print(string.format("Rate:  %2d mB/t    | Plasma: %s",
        metrics.injectionRate, Fmt.temp(metrics.plasmaTemp)))
    print(string.format("Case:  %-10s | Laser:  %s (%s)",
        Fmt.temp(metrics.caseTemp),
        Fmt.joulesAsFE(metrics.laserEnergyJ),
        metrics.laserReady and "READY" or "CHARGING"))
    print(string.format("Hohl:  %-10s | Formed: %s",
        metrics.hohlraumReady and "LOADED" or "EMPTY",
        metrics.formed and "YES" or "NO"))
    if status.igniteMessage and status.igniteMessage ~= "" then
        term.setTextColor(colors.cyan)
        print("Note:  " .. status.igniteMessage)
    end
end

local function publishTelemetry(metrics, status)
    local payload = {}
    for k, v in pairs(metrics) do payload[k] = v end
    payload.mode = status.mode
    payload.estop = status.estop
    payload.igniteState = status.igniteState
    payload.igniteMessage = status.igniteMessage
    payload.alarms = status.alarms
    payload.severity = status.severity

    local pkt = Protocol.makeTelemetry(cfg.nodeId, Protocol.SUBSYSTEM.REACTOR, payload)
    Net.broadcast(pkt)
end

local function handleCommand(senderId, pkt)
    local okVal, errVal = Protocol.validateCmd(pkt)
    if not okVal then
        Net.send(senderId, Protocol.makeCmdAck(pkt.seq, false, errVal))
        return
    end

    local d = pkt.data
    if d.targetId and d.targetId ~= cfg.nodeId and d.targetId ~= os.getComputerID() then
        return
    end

    local ok, msg = false, "Unhandled command"
    local nowMs = os.epoch("utc")
    local mergedPower = getLiveMerged(powerNodes, "power:", Protocol.mergePower, nowMs)
    local mergedFuel = getLiveMerged(fuelNodes, "fuel:", Protocol.mergeFuel, nowMs)
    if d.cmd == Protocol.CMD.IGNITE then
        ok, msg = logic:requestIgnite(lastMetrics, mergedFuel, nowMs)
    elseif d.cmd == Protocol.CMD.SHUTDOWN then
        ok, msg = logic:requestShutdown()
    elseif d.cmd == Protocol.CMD.EMERGENCY_STOP then
        ok, msg = logic:triggerEstop("Operator E-STOP")
        hw:applySafeState(false)
    elseif d.cmd == Protocol.CMD.SET_INJECTION_RATE then
        ok, msg = logic:setManualRate(d.args.rate)
    elseif d.cmd == Protocol.CMD.SET_MODE then
        ok, msg = logic:setMode(d.args.mode)
    elseif d.cmd == Protocol.CMD.SET_AUTO_THRESHOLDS then
        ok, msg = logic:setAutoThresholds(d.args)
    elseif d.cmd == Protocol.CMD.REQUEST_STATUS then
        if lastMetrics then
            local _, status = logic:step(lastMetrics, mergedPower, mergedFuel, nowMs)
            publishTelemetry(lastMetrics, status)
        end
        ok, msg = true, "Status published"
    else
        return -- Ignore commands meant for facility_rtu (e.g. SET_TURBINE_DUMP_MODE)
    end

    Net.send(senderId, Protocol.makeCmdAck(pkt.seq, ok, msg))
end

local function pollAndControlLoop()
    while true do
        local nowMs = os.epoch("utc")
        local powerData = getLiveMerged(powerNodes, "power:", Protocol.mergePower, nowMs)
        local fuelData = getLiveMerged(fuelNodes, "fuel:", Protocol.mergeFuel, nowMs)
        local laserData = rtuWatchdog:isAlive(Protocol.SUBSYSTEM.LASER, nowMs) and latestLaser or nil

        local metrics = hw:read()
        -- Prefer dedicated laser_plc telemetry when online
        if laserData then
            metrics.laserConnected = laserData.connected == true
            metrics.laserEnergyJ = laserData.laserEnergyJ or 0
            metrics.laserMaxEnergyJ = laserData.laserMaxEnergyJ or 5000000000
            metrics.laserPct = laserData.laserPct or 0
            metrics.laserReady = laserData.laserReady == true
            metrics.laserPrepping = laserData.prepping == true
            metrics.laserCubesEnabled = laserData.cubesEnabled == true
            metrics.laserRemote = true
        end
        lastMetrics = metrics

        local actions, status = logic:step(metrics, powerData, fuelData, nowMs)
        if laserData then
            -- Dispatch remote laser fire pulse once on rising edge
            if actions.fireLaser and not wasFiringRemoteLaser then
                Net.broadcast(Protocol.makeCmd(Protocol.CMD.FIRE_LASER, {}))
            end
            wasFiringRemoteLaser = actions.fireLaser == true
            actions.fireLaser = false -- handled remotely by laser_plc
        else
            wasFiringRemoteLaser = false
        end

        hw:applyActions(actions)
        publishTelemetry(metrics, status)
        renderConsole(metrics, status)

        sleep(cfg.pollIntervalSec)
    end
end

local function netListenerLoop()
    while true do
        local senderId, pkt = Net.receive(1.0)
        if senderId and pkt then
            if pkt.type == Protocol.MSG.CMD then
                handleCommand(senderId, pkt)
            elseif pkt.type == Protocol.MSG.TELEMETRY then
                local sub = pkt.data.subsystem or pkt.data.groupId
                local nid = tostring(pkt.data.nodeId or senderId)
                if sub == Protocol.SUBSYSTEM.POWER then
                    powerNodes[nid] = pkt.data.metrics
                    rtuWatchdog:touch("power:" .. nid)
                elseif sub == Protocol.SUBSYSTEM.FUEL then
                    fuelNodes[nid] = pkt.data.metrics
                    rtuWatchdog:touch("fuel:" .. nid)
                elseif sub == Protocol.SUBSYSTEM.LASER then
                    latestLaser = pkt.data.metrics
                    rtuWatchdog:touch(Protocol.SUBSYSTEM.LASER)
                end
            elseif pkt.type == Protocol.MSG.PING then
                Net.send(senderId, Protocol.makePong(pkt.seq))
            end
        end
    end
end

local ok, err = pcall(parallel.waitForAny, pollAndControlLoop, netListenerLoop)
-- Fail-safe on Ctrl+T or unexpected error: hold laser safely (do not fire!)
hw:applySafeState(true)
if not ok and err ~= "Terminated" then
    printError("reactor_plc stopped: " .. tostring(err))
else
    print("reactor_plc stopped cleanly (laser held safe).")
end
