-- controller/laser_plc.lua
-- Dedicated field PLC for ONLY the final Laser Amplifier (3rd amplifier in the array).
-- Monitors charge until >= 400 MFE (1 GJ) = READY, and pulses the beam on CMD.FIRE_LASER.
-- Energy Cubes feeding the emitters are controlled by the separate laser_cubes_plc computer.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local Fmt = require("common.fmt")
local LaserHW = require("controller.laser_hw")

local CONFIG_PATH = "laser_plc.json"

local DEFAULT_CONFIG = {
    nodeId = "laser_plc",
    netKey = "",
    pollIntervalSec = 0.5,
    laserReadyJoules = Protocol.LASER_READY_JOULES, -- 1 GJ = 400 MFE
    firePulseMs = 500,
    laserPeripheral = "",  -- Set exact peripheral name if >1 amplifier is on this cable
    fireViaRelay = false,  -- false = direct LaserAmplifier.setRedstoneMode("DISABLED"/"HIGH")
    laserRelaySide = "back",
}

local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
local hasSecret, secretSource = Net.configureSecret(cfg.netKey)
local modems = Net.openAllModems()

local hw = LaserHW.new(cfg)
local found = hw:discover()
hw:initSafety()

local firingUntilMs = 0
local lastMetrics = nil
local statusNote = "Idle (final amplifier HELD)"

local function renderConsole(metrics)
    term.setBackgroundColor(colors.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColor(colors.lime)
    print(string.format("=== LASER AMP PLC [%s] ===", cfg.nodeId))
    term.setTextColor(colors.lightGray)
    print(string.format("Modems: %d | Auth: %s", #modems, hasSecret and secretSource or "OPEN"))
    print(string.format("Amp: %s", tostring(found.laser or "NOT FOUND")))
    print(string.rep("-", 40))

    if not metrics then return end
    local stateStr = "CHARGING / IDLE"
    local stateCol = colors.yellow
    if os.epoch("utc") < firingUntilMs then
        stateStr = "FIRING!"
        stateCol = colors.red
    elseif metrics.laserReady then
        stateStr = "READY (>=400 MFE)"
        stateCol = colors.lime
    end

    term.setTextColor(stateCol)
    print("Status: " .. stateStr)
    term.setTextColor(colors.white)
    print(string.format("Charge: %s / %s (%s)",
        Fmt.joulesAsFE(metrics.laserEnergyJ),
        Fmt.joulesAsFE(metrics.laserReadyJoules),
        Fmt.pct(metrics.laserPct, 1)))
    term.setTextColor(colors.cyan)
    print("Note:   " .. statusNote)
end

local function publishTelemetry(metrics)
    local payload = {}
    for k, v in pairs(metrics) do payload[k] = v end
    payload.firing = os.epoch("utc") < firingUntilMs
    payload.statusNote = statusNote
    Net.broadcast(Protocol.makeTelemetry(cfg.nodeId, Protocol.SUBSYSTEM.LASER, payload))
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

    if d.cmd == Protocol.CMD.FIRE_LASER then
        if not lastMetrics or not lastMetrics.laserReady then
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, false, "Final Laser Amplifier below 400 MFE"))
            return
        end
        firingUntilMs = os.epoch("utc") + cfg.firePulseMs
        hw:setLaserFiring(true)
        statusNote = "FIRING 400+ MFE ignition beam!"
        Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser beam fired"))
    elseif d.cmd == Protocol.CMD.EMERGENCY_STOP or d.cmd == Protocol.CMD.SHUTDOWN then
        firingUntilMs = 0
        hw:applySafeState()
        statusNote = "Safe state enforced (laser HELD)"
        if d.cmd == Protocol.CMD.EMERGENCY_STOP then
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser PLC safe-stopped"))
        end
    elseif d.cmd == Protocol.CMD.REQUEST_STATUS then
        if lastMetrics then publishTelemetry(lastMetrics) end
        Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser status published"))
    end
end

local function pollLoop()
    while true do
        local nowMs = os.epoch("utc")
        local metrics = hw:read()
        lastMetrics = metrics

        if firingUntilMs > 0 and nowMs >= firingUntilMs then
            firingUntilMs = 0
            hw:setLaserFiring(false)
            statusNote = "Beam fired; laser returned to HOLD"
        end

        publishTelemetry(metrics)
        renderConsole(metrics)
        sleep(cfg.pollIntervalSec)
    end
end

local function netListenerLoop()
    while true do
        local senderId, pkt = Net.receive(0.5)
        if senderId and pkt then
            if pkt.type == Protocol.MSG.CMD then
                handleCommand(senderId, pkt)
            elseif pkt.type == Protocol.MSG.PING then
                Net.send(senderId, Protocol.makePong(pkt.seq))
            end
        end
    end
end

local ok, err = pcall(parallel.waitForAny, pollLoop, netListenerLoop)
hw:applySafeState()
if not ok and err ~= "Terminated" then
    printError("laser_plc stopped: " .. tostring(err))
else
    print("laser_plc stopped cleanly (laser HELD).")
end
