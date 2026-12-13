-- controller/facility_rtu.lua
-- Field RTU entrypoint for Power (Boiler -> Turbine -> Induction Matrix) and Fuel (Tanks/Separators/SNAs).
-- Can run as one combined node or split into power_rtu / fuel_rtu via config flags.

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local Fmt = require("common.fmt")
local FacilityHW = require("controller.facility_hw")

local CONFIG_PATH = "facility_rtu.json"

local DEFAULT_CONFIG = {
    nodeId = "facility_rtu_" .. tostring(os.getComputerID()),
    netKey = "",
    pollIntervalSec = 1.0,
    rescanIntervalSec = 15.0,
    enablePower = true,
    enableFuel = true,
}

local cfg = Config.loadOrCreate(CONFIG_PATH, DEFAULT_CONFIG)
local hasSecret, secretSource = Net.configureSecret(cfg.netKey)
local modems = Net.openAllModems()

local hw = FacilityHW.new(cfg)
local summary = hw:discover()
local lastRescanMs = os.epoch("utc")
local lastPower = nil
local lastFuel = nil

local function renderConsole()
    term.setBackgroundColor(colors.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColor(colors.lime)
    print(string.format("=== FACILITY RTU [%s] ===", cfg.nodeId))
    term.setTextColor(colors.lightGray)
    print(string.format("Modems: %d | Auth: %s", #modems, hasSecret and secretSource or "OPEN"))
    print(string.format("Boiler:%s Turb:%d Matrix:%s Tanks:%d Sep:%d SNA:%d",
        summary.boiler and "Y" or "N", summary.turbines, summary.matrix and "Y" or "N",
        summary.chemTanks, summary.separators, summary.snas))
    print(string.rep("-", 44))

    if cfg.enablePower and lastPower then
        term.setTextColor(colors.cyan)
        print(string.format("BOILER:  %s | Boil: %s | H2O:%s",
            Fmt.temp(lastPower.boiler.temp),
            Fmt.mbRate(lastPower.boiler.boilRate),
            Fmt.pct(lastPower.boiler.waterPct, 0)))
        print(string.format("TURBINE: %s | Flow: %s | %s",
            Fmt.joulesRateAsFE(lastPower.turbine.productionJ),
            Fmt.mbRate(lastPower.turbine.flowRate),
            lastPower.turbine.dumpMode))
        print(string.format("MATRIX:  %s (%s) | Net: %s",
            Fmt.joulesAsFE(lastPower.matrix.energyJ),
            Fmt.pct(lastPower.matrix.filledPct, 1),
            Fmt.joulesRateAsFE(lastPower.matrix.netJ, { signed = true })))
    end

    if cfg.enableFuel and lastFuel then
        term.setTextColor(colors.yellow)
        print(string.format("DEUT:    %s (%s) | Sep: %d/%d",
            Fmt.mb(lastFuel.deuteriumAmount),
            Fmt.pct(lastFuel.deuteriumPct, 1),
            lastFuel.separators.active, lastFuel.separators.count))
        print(string.format("TRIT:    %s (%s) | SNA: %s (%d/%d sun)",
            Fmt.mb(lastFuel.tritiumAmount),
            Fmt.pct(lastFuel.tritiumPct, 1),
            Fmt.mbRate(lastFuel.snas.productionRate),
            lastFuel.snas.sunlit, lastFuel.snas.count))
    end
end

local function hasPowerHardware()
    return (summary.boiler ~= nil) or (summary.matrix ~= nil) or ((summary.turbines or 0) > 0)
end

local function hasFuelHardware()
    return ((summary.chemTanks or 0) > 0) or ((summary.separators or 0) > 0) or ((summary.snas or 0) > 0)
end

local function publishAll()
    if cfg.enablePower and hasPowerHardware() and lastPower then
        Net.broadcast(Protocol.makeTelemetry(cfg.nodeId, Protocol.SUBSYSTEM.POWER, lastPower))
    end
    if cfg.enableFuel and hasFuelHardware() and lastFuel then
        Net.broadcast(Protocol.makeTelemetry(cfg.nodeId, Protocol.SUBSYSTEM.FUEL, lastFuel))
    end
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

    if d.cmd == Protocol.CMD.SET_TURBINE_DUMP_MODE and cfg.enablePower and (summary.turbines or 0) > 0 then
        local ok, msg = hw:setTurbineDumpMode(d.args.mode, d.args.turbineId)
        Net.send(senderId, Protocol.makeCmdAck(pkt.seq, ok, msg))
    elseif d.cmd == Protocol.CMD.REQUEST_STATUS then
        publishAll()
        Net.send(senderId, Protocol.makeCmdAck(pkt.seq, true, "RTU status published"))
    end
end

local function pollLoop()
    while true do
        local nowMs = os.epoch("utc")
        if (nowMs - lastRescanMs) >= (cfg.rescanIntervalSec * 1000) then
            summary = hw:discover()
            lastRescanMs = nowMs
        end

        if cfg.enablePower then
            lastPower = hw:readPower()
        end
        if cfg.enableFuel then
            lastFuel = hw:readFuel()
        end

        publishAll()
        renderConsole()
        sleep(cfg.pollIntervalSec)
    end
end

local function netListenerLoop()
    while true do
        local senderId, pkt = Net.receive(1.0)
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
if not ok and err ~= "Terminated" then
    printError("facility_rtu stopped: " .. tostring(err))
else
    print("facility_rtu stopped cleanly.")
end
