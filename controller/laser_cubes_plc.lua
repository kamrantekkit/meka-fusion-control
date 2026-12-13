-- controller/laser_cubes_plc.lua
-- Dedicated field PLC for the Energy Cubes feeding the 9 Laser Emitters.
-- Listens for PREP_LASER commands from Control Center and SUBSYSTEM.LASER telemetry
-- from laser_plc; automatically shuts off Energy Cubes once final amplifier hits >= 400 MFE
-- or if laser_plc link drops (fail-safe).

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local Fmt = require("common.fmt")
local CubesHW = require("controller.laser_cubes_hw")

local CONFIG_PATH = "laser_cubes_plc.json"

local DEFAULT_CONFIG = {
    nodeId = "laser_cubes_plc",
    netKey = "",
    pollIntervalSec = 0.5,
    laserTimeoutMs = 5000,
    prepViaRelay = false, -- false = direct EnergyCube.setRedstoneMode("DISABLED"/"HIGH")
    prepRelaySide = "left",
}

local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
local hasSecret, secretSource = Net.configureSecret(cfg.netKey)
local modems = Net.openAllModems()

local hw = CubesHW.new(cfg)
local found = hw:discover()
hw:initSafety()

local laserWatchdog = Net.Watchdog.new(cfg.laserTimeoutMs)
local latestLaser = nil
local prepping = false
local lastMetrics = nil
local statusNote = "Idle (Energy Cubes HELD OFF)"

local function renderConsole(metrics, laserAlive)
    term.setBackgroundColor(colors.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColor(colors.lime)
    print(string.format("=== LASER CUBES PLC [%s] ===", cfg.nodeId))
    term.setTextColor(colors.lightGray)
    print(string.format("Modems: %d | Auth: %s | Cubes: %d",
        #modems, hasSecret and secretSource or "OPEN", found.cubes or 0))
    print(string.format("Laser Link: %s", laserAlive and "ONLINE" or "OFFLINE"))
    print(string.rep("-", 40))

    if not metrics then return end
    term.setTextColor(prepping and colors.yellow or colors.lightGray)
    print("PREP:   " .. (prepping and "ACTIVE (FLOWING)" or "IDLE (OFF)"))
    term.setTextColor(colors.white)
    print(string.format("Cubes:  %s / %s (%s)",
        Fmt.joulesAsFE(metrics.cubesEnergyJ),
        Fmt.joulesAsFE(metrics.cubesMaxEnergyJ),
        Fmt.pct(metrics.cubesPct, 0)))
    if latestLaser and laserAlive then
        print(string.format("Amp:    %s (%s)",
            Fmt.joulesAsFE(latestLaser.laserEnergyJ or 0),
            latestLaser.laserReady and "READY" or "CHARGING"))
    end
    term.setTextColor(colors.cyan)
    print("Note:   " .. statusNote)
end

local function publishTelemetry(metrics)
    local payload = {}
    for k, v in pairs(metrics) do payload[k] = v end
    payload.prepping = prepping
    payload.statusNote = statusNote
    Net.broadcast(Protocol.makeTelemetry(cfg.nodeId, Protocol.SUBSYSTEM.LASER_CUBES, payload))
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

    if d.cmd == Protocol.CMD.PREP_LASER then
        local active = d.args.active ~= false
        local laserAlive = laserWatchdog:isAlive(Protocol.SUBSYSTEM.LASER)
        if active and not laserAlive then
            prepping = false
            hw:setPrepEnabled(false)
            statusNote = "Cannot PREP: laser_plc offline!"
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, false, statusNote))
        elseif active and latestLaser and latestLaser.laserReady then
            prepping = false
            hw:setPrepEnabled(false)
            statusNote = "Laser already at >= 400 MFE (READY)"
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, statusNote))
        elseif active then
            prepping = true
            hw:setPrepEnabled(true)
            statusNote = "Energy Cubes ON -> charging 9 emitters..."
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser PREP started"))
        else
            prepping = false
            hw:setPrepEnabled(false)
            statusNote = "Laser PREP cancelled (cubes OFF)"
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser PREP stopped"))
        end
    elseif d.cmd == Protocol.CMD.FIRE_LASER or d.cmd == Protocol.CMD.EMERGENCY_STOP or d.cmd == Protocol.CMD.SHUTDOWN then
        prepping = false
        hw:applySafeState()
        statusNote = "Cubes OFF (safe state)"
        if d.cmd == Protocol.CMD.EMERGENCY_STOP then
            Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser Cubes PLC safe-stopped"))
        end
    elseif d.cmd == Protocol.CMD.REQUEST_STATUS then
        if lastMetrics then publishTelemetry(lastMetrics) end
        Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "Laser cubes status published"))
    end
end

local function pollLoop()
    while true do
        local nowMs = os.epoch("utc")
        local laserAlive = laserWatchdog:isAlive(Protocol.SUBSYSTEM.LASER, nowMs)
        local metrics = hw:read()
        lastMetrics = metrics

        if prepping then
            if not laserAlive then
                -- Fail-safe: stop feeding emitters if we lose sight of final amplifier
                prepping = false
                hw:setPrepEnabled(false)
                metrics.cubesEnabled = false
                statusNote = "PREP ABORTED: laser_plc link lost"
            elseif latestLaser and latestLaser.laserReady then
                prepping = false
                hw:setPrepEnabled(false)
                metrics.cubesEnabled = false
                statusNote = "PREP COMPLETE (>= 400 MFE READY)"
            end
        end

        publishTelemetry(metrics)
        renderConsole(metrics, laserAlive)
        sleep(cfg.pollIntervalSec)
    end
end

local function netListenerLoop()
    while true do
        local senderId, pkt = Net.receive(0.5)
        if senderId and pkt then
            if pkt.type == Protocol.MSG.CMD then
                handleCommand(senderId, pkt)
            elseif pkt.type == Protocol.MSG.TELEMETRY then
                local sub = pkt.data.subsystem or pkt.data.groupId
                if sub == Protocol.SUBSYSTEM.LASER then
                    latestLaser = pkt.data.metrics
                    laserWatchdog:touch(Protocol.SUBSYSTEM.LASER)
                end
            elseif pkt.type == Protocol.MSG.PING then
                Net.send(senderId, Protocol.makePong(pkt.seq))
            end
        end
    end
end

local ok, err = pcall(parallel.waitForAny, pollLoop, netListenerLoop)
hw:applySafeState()
if not ok and err ~= "Terminated" then
    printError("laser_cubes_plc stopped: " .. tostring(err))
else
    print("laser_cubes_plc stopped cleanly (Energy Cubes OFF).")
end
