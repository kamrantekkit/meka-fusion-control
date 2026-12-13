-- sim/run_sim.lua
-- CraftOS-PC automated test runner for meka-fusion-control.

if package and fs and fs.exists("/repo/common/protocol.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local Fmt = require("common.fmt")
local Config = require("common.config")
local Net = require("common.net")
local UI = require("common.ui_util")
local MockSurface = require("sim.mock_surface")
local MockMek = require("sim.mock_mekanism")
local ReactorLogic = require("controller.reactor_logic")
local ReactorHW = require("controller.reactor_hw")
local FacilityHW = require("controller.facility_hw")
local LaserHW = require("controller.laser_hw")
local LaserCubesHW = require("controller.laser_cubes_hw")
local HMIBase = require("monitor.hmi_base")
local UIReactor = require("monitor.ui_reactor")
local UIPower = require("monitor.ui_power")
local UIFuel = require("monitor.ui_fuel")
local UIOverview = require("monitor.ui_overview")

local passed = 0

local function assertTrue(cond, msg)
    if not cond then
        error("TEST FAILED: " .. tostring(msg), 2)
    end
    passed = passed + 1
end

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("TEST FAILED: %s (expected %s, got %s)",
            tostring(msg), tostring(expected), tostring(actual)), 2)
    end
    passed = passed + 1
end

print("=== Running meka-fusion-control Stage 1 Tests ===")

-- 1. common/fmt.lua
assertEq(Fmt.joulesToFE(1000000000), 400000000, "1 GJ should equal 400 MFE")
assertEq(Fmt.feToJoules(400000000), 1000000000, "400 MFE should equal 1 GJ")
assertEq(Fmt.fe(0), "0 FE", "0 FE format")
assertEq(Fmt.fe(400000000), "400.0 MFE", "400 MFE format")
assertEq(Fmt.joulesAsFE(1000000000), "400.0 MFE", "1 GJ formatted as FE")
assertEq(Fmt.joules(1000000000), "1.00 GJ", "1 GJ formatted as Joules")
assertEq(Fmt.feRate(1250000, { signed = true }), "+1.25 MFE/t", "Positive signed FE/t")
assertEq(Fmt.feRate(-450000, { signed = true }), "-450.0 kFE/t", "Negative signed FE/t")
assertEq(Fmt.mb(500), "500 mB", "mB base unit")
assertEq(Fmt.mb(12500), "12.5 B", "mB -> B scaling")
assertEq(Fmt.mbRate(2000), "2.00 B/t", "mB/t scaling")
assertEq(Fmt.temp(100000000), "100.0 MK", "100 MK plasma temp")
assertEq(Fmt.pct(0.854), "85.4%", "Percentage formatting")
assertEq(Fmt.pct(1.5, 0), "100%", "Percentage clamping high")
assertEq(Fmt.pct(-0.2, 0), "0%", "Percentage clamping low")
assertEq(Fmt.duration(45), "45s", "Duration seconds")
assertEq(Fmt.duration(185), "3m 5s", "Duration min/sec")
assertEq(Fmt.duration(5400), "1h 30m", "Duration hr/min")
assertEq(Fmt.duration(400000), ">99h", "Duration overflow cap")
assertEq(Fmt.duration(nil), "--", "Duration nil fallback")
assertEq(Fmt.fe(0 / 0), "--", "NaN fallback")

-- ETA calculations (20 ticks/sec)
-- 2000 mB remaining at -10 mB/t = 200 ticks = 10s
assertEq(Fmt.etaSeconds(2000, 0, -10), 10, "Fuel drain ETA")
-- Charging from 500 to 1500 at +50/t = 20 ticks = 1s
assertEq(Fmt.etaSeconds(500, 1500, 50), 1, "Battery charge ETA")
-- Moving away from target -> nil
assertEq(Fmt.etaSeconds(500, 1500, -50), nil, "Wrong direction ETA must be nil")
assertEq(Fmt.etaSeconds(500, 1500, 0), nil, "Zero rate ETA must be nil")

-- 2. common/protocol.lua
assertEq(Protocol.PROTOCOL, "mek_fusion_v1", "Protocol ID")
assertEq(Protocol.LASER_READY_FE, 400000000, "Laser ready FE constant")
assertEq(Protocol.LASER_READY_JOULES, 1000000000, "Laser ready Joules constant")

-- Injection rate clamping (even 0..98)
assertEq(Protocol.clampInjectionRate(-5), 0, "Clamp negative injection rate")
assertEq(Protocol.clampInjectionRate(0), 0, "Clamp 0 injection rate")
assertEq(Protocol.clampInjectionRate(3), 2, "Clamp odd injection rate down to even")
assertEq(Protocol.clampInjectionRate(98), 98, "Clamp max injection rate")
assertEq(Protocol.clampInjectionRate(120), 98, "Clamp over-max injection rate")

-- Telemetry validation (reactor, power w/ boiler+turbine+matrix, fuel)
local rPkt = Protocol.makeTelemetry("reactor_plc", Protocol.SUBSYSTEM.REACTOR, {
    ignited = true,
    plasmaTemp = 150000000,
    injectionRate = 4,
    laserEnergy = 1000000000,
    laserReady = true,
})
assertTrue(Protocol.validateTelemetry(rPkt), "Reactor TELEMETRY should validate")

local pPkt = Protocol.makeTelemetry("facility_rtu", Protocol.SUBSYSTEM.POWER, {
    boiler = { formed = true, temp = 420, boilRate = 128000, waterPct = 0.95, steamPct = 0.12 },
    turbine = { formed = true, productionJ = 25000000, flowRate = 128000, dumpMode = Protocol.DUMP_MODE.DUMPING_EXCESS },
    matrix = { formed = true, energyJ = 5e12, maxEnergyJ = 1e13, lastInputJ = 25e6, lastOutputJ = 10e6 },
})
assertTrue(Protocol.validateTelemetry(pPkt), "Power TELEMETRY (boiler+turbine+matrix) should validate")

local badSubPkt = Protocol.makeTelemetry("node_x", "invalid_sub", {})
assertTrue(not Protocol.validateTelemetry(badSubPkt), "Invalid subsystem must fail telemetry validation")

-- Command validation
local igniteCmd = Protocol.makeCmd(Protocol.CMD.IGNITE, {}, nil, { ts = 50000, seq = 1, senderId = 2 })
assertTrue(Protocol.validateCmd(igniteCmd), "IGNITE CMD should validate")

local rateCmd = Protocol.makeCmd(Protocol.CMD.SET_INJECTION_RATE, { rate = 12 })
assertTrue(Protocol.validateCmd(rateCmd), "SET_INJECTION_RATE CMD should validate")

local badRateCmd = Protocol.makeCmd(Protocol.CMD.SET_INJECTION_RATE, { rate = "fast" })
assertTrue(not Protocol.validateCmd(badRateCmd), "Non-numeric rate CMD must fail")

local modeCmd = Protocol.makeCmd(Protocol.CMD.SET_MODE, { mode = Protocol.MODE.AUTO })
assertTrue(Protocol.validateCmd(modeCmd), "SET_MODE AUTO should validate")

local dumpCmd = Protocol.makeCmd(Protocol.CMD.SET_TURBINE_DUMP_MODE, { mode = Protocol.DUMP_MODE.DUMPING_EXCESS })
assertTrue(Protocol.validateCmd(dumpCmd), "SET_TURBINE_DUMP_MODE should validate")

local badDumpCmd = Protocol.makeCmd(Protocol.CMD.SET_TURBINE_DUMP_MODE, { mode = "EXPLODE" })
assertTrue(not Protocol.validateCmd(badDumpCmd), "Invalid dump mode must fail")

local ackPkt = Protocol.makeCmdAck(1, true, "Laser fired")
assertTrue(Protocol.validate(ackPkt, Protocol.MSG.CMD_ACK), "CMD_ACK should validate")

-- 3. common/config.lua recursive default merge
local tmpCfg = "tmp_fusion_cfg.json"
if fs.exists(tmpCfg) then fs.delete(tmpCfg) end
local cfg = Config.loadOrCreate(tmpCfg, { a = 1, nested = { x = 10, y = 20 } })
assertEq(cfg.nested.x, 10, "Default load failed")
cfg.nested.x = 42
Config.save(tmpCfg, cfg)
local reloaded = Config.load(tmpCfg, { a = 1, b = 2, nested = { x = 10, y = 20, z = 30 } })
assertTrue(reloaded.b == 2 and reloaded.nested.x == 42 and reloaded.nested.z == 30, "Config merge failed")
fs.delete(tmpCfg)

-- 4. common/net.lua signing, tampering, replay & Watchdog
Net.setSecret("fusion-secret")
Net.sign(igniteCmd)
assertTrue(Net.verify(igniteCmd, 50500), "Signed packet should pass")
assertTrue(not Net.verify(igniteCmd, 50600), "Replayed packet must fail")
igniteCmd.data.cmd = Protocol.CMD.EMERGENCY_STOP
assertTrue(not Net.verify(igniteCmd, 50700), "Tampered packet must fail")
Net.setSecret(nil)

local wd = Net.Watchdog.new(2000)
wd:touch("reactor_plc", 1000)
assertTrue(wd:isAlive("reactor_plc", 2500), "Watchdog should be alive at 1.5s")
assertTrue(not wd:isAlive("reactor_plc", 3001), "Watchdog must trip after 2s")

-- 5. common/ui_util.lua double-buffered render at 2x2 (39x26) and 3x1 horiz (57x10)
local dev2x2 = MockSurface.new(39, 26)
local win2x2 = window.create(dev2x2, 1, 1, 39, 26, false)
local hb = UI.Hitboxes.new()
win2x2.setVisible(false)
UI.drawHeader(win2x2, "REACTOR MGMT", "OK", "AUTO")
UI.drawButton(win2x2, hb, 2, 4, "[IGNITE]", "CMD_IGNITE", {}, colors.white, colors.green)
win2x2.setVisible(true)
assertEq(hb:hit(4, 4), "CMD_IGNITE", "2x2 hitbox dispatch failed")
assertEq(UI.progressBar(0.5, 6), "[###...]", "Progress bar format mismatch")

local dev3x1 = MockSurface.new(57, 10)
local win3x1 = window.create(dev3x1, 1, 1, 57, 10, false)
win3x1.setVisible(false)
UI.drawHeader(win3x1, "POWER: BOILER -> TURBINE -> BATTERY", "OK", "12.5 MFE/t")
win3x1.setVisible(true)

-- =========================================================================
-- STAGE 2 TESTS: ReactorLogic FSM, Auto-Load, Alarms, E-STOP & HW Wrappers
-- =========================================================================

-- 6. ReactorLogic pre-flight & guided ignition FSM
local logic = ReactorLogic.new({ autoMaxRate = 20, firePulseMs = 500, verifyTimeoutMs = 5000 })

local baseReactor = {
    formed = true,
    ignited = false,
    hohlraumReady = true,
    laserEnergyJ = 1000000000, -- 400 MFE
    injectionRate = 0,
    deuteriumAmount = 500,
    tritiumAmount = 500,
}
local baseFuel = { deuteriumAmount = 8000000, tritiumAmount = 8000000, deuteriumPct = 0.8, tritiumPct = 0.8 }
local basePower = {
    boiler = { formed = true, waterPct = 0.9, steamPct = 0.1 },
    turbine = { formed = true, flowRate = 100000, maxFlowRate = 11040000 },
    matrix = { formed = true, filledPct = 0.5 },
}

-- Fail: laser below 400 MFE
local lowLaser = { formed = true, ignited = false, hohlraumReady = true, laserEnergyJ = 500000000, deuteriumAmount = 100, tritiumAmount = 100 }
local okLow, _ = logic:requestIgnite(lowLaser, baseFuel, 1000)
assertTrue(not okLow, "Ignition must fail when laser < 400 MFE")
assertEq(logic.igniteState, Protocol.IGNITE_STATE.FAILED, "State should be FAILED on low laser")

-- Fail: no hohlraum
local noHohl = { formed = true, ignited = false, hohlraumReady = false, laserEnergyJ = 1000000000, deuteriumAmount = 100, tritiumAmount = 100 }
local okHohl, _ = logic:requestIgnite(noHohl, baseFuel, 1000)
assertTrue(not okHohl, "Ignition must fail without Hohlraum")

-- Pass: guided ignition FIRING -> VERIFYING -> IGNITED
local okIgn, _ = logic:requestIgnite(baseReactor, baseFuel, 1000)
assertTrue(okIgn, "Ignition should start when pre-flight passes")
assertEq(logic.igniteState, Protocol.IGNITE_STATE.FIRING, "State should be FIRING")

local actFire, _ = logic:step(baseReactor, basePower, baseFuel, 1200)
assertTrue(actFire.fireLaser, "Laser must fire during pulse window")
assertEq(actFire.setInjectionRate, 2, "Startup injection rate should be 2")

local actVerify, _ = logic:step(baseReactor, basePower, baseFuel, 1600)
assertTrue(not actVerify.fireLaser and actVerify.holdLaser, "Laser must hold after pulse")
assertEq(logic.igniteState, Protocol.IGNITE_STATE.VERIFYING, "State should transition to VERIFYING")

baseReactor.ignited = true
baseReactor.injectionRate = 2
local _, stIgn = logic:step(baseReactor, basePower, baseFuel, 2000)
assertEq(stIgn.igniteState, Protocol.IGNITE_STATE.IGNITED, "State should transition to IGNITED")

-- 7. AUTO-LOAD throttling, anti-flameout idle & fuel floor
assertTrue(logic:setMode(Protocol.MODE.AUTO), "Should enter AUTO mode")
-- Battery 20% (<= 40% low) -> autoMaxRate (20)
basePower.matrix.filledPct = 0.20
local actMax = logic:step(baseReactor, basePower, baseFuel, 2500)
assertEq(actMax.setInjectionRate, 20, "AUTO should ramp to maxAutoRate when battery low")

-- Battery 95% (>= 90% high) -> anti-flameout idle (2, NOT 0!)
basePower.matrix.filledPct = 0.95
baseReactor.injectionRate = 20
local actIdle, stIdle = logic:step(baseReactor, basePower, baseFuel, 3000)
assertEq(actIdle.setInjectionRate, 2, "AUTO must drop to 2 mB/t anti-flameout idle when battery full")
assertTrue(stIdle.alarms[Protocol.ALARM.BATTERY_FULL], "BATTERY_FULL alarm should be set")

-- Fuel floor (< 15% Tritium) -> force 2 mB/t even when battery low!
basePower.matrix.filledPct = 0.20
baseFuel.tritiumPct = 0.10
local actFloor, stFloor = logic:step(baseReactor, basePower, baseFuel, 3500)
assertEq(actFloor.setInjectionRate, 2, "AUTO must throttle to 2 mB/t when Tritium < 15%")
assertTrue(stFloor.alarms[Protocol.ALARM.LOW_TRITIUM], "LOW_TRITIUM alarm should be set")
assertEq(stFloor.severity, Protocol.SEVERITY.WARN, "Severity should be WARN at 10% Tritium")

-- Boiler water low alarm
basePower.boiler.waterPct = 0.10
local _, stBoiler = logic:step(baseReactor, basePower, baseFuel, 4000)
assertTrue(stBoiler.alarms[Protocol.ALARM.BOILER_WATER_LOW], "BOILER_WATER_LOW alarm should be set")

-- 8. E-STOP fail-safe
logic:triggerEstop("Test E-STOP")
local actEstop, stEstop = logic:step(baseReactor, basePower, baseFuel, 4500)
assertEq(actEstop.setInjectionRate, 0, "E-STOP must force injection rate 0")
assertTrue(actEstop.holdLaser and actEstop.fuelCutRelay, "E-STOP must hold laser and assert fuelCutRelay")
assertEq(stEstop.severity, Protocol.SEVERITY.CRITICAL, "E-STOP must be CRITICAL severity")
local okAutoWhileEstop = logic:setMode(Protocol.MODE.AUTO)
assertTrue(not okAutoWhileEstop, "Must block AUTO mode while E-STOP latched")
logic:requestShutdown()
assertTrue(not logic.estop, "Shutdown should clear E-STOP latch")

-- 9. ReactorHW & FacilityHW integration with mock_mekanism
local function makeMockPeriphApi(map)
    return {
        getNames = function()
            local out = {}
            for k in pairs(map) do table.insert(out, k) end
            return out
        end,
        getType = function(name)
            return map[name] and map[name].type or nil
        end,
        hasType = function(name, t)
            return map[name] and map[name].type == t
        end,
        wrap = function(name)
            return map[name] and map[name].obj or nil
        end,
    }
end

local mockReactor = MockMek.newFusionReactor({ ignited = false, injectionRate = 0 })
local mockLaser = MockMek.newLaserAmplifier({
    energy = 1000000000,
    onFire = function() mockReactor._state.ignited = true end,
})
local mockRelay = MockMek.newRedstoneRelay()

local rPeriph = makeMockPeriphApi({
    fusionReactorLogicAdapter_0 = { type = "fusionReactorLogicAdapter", obj = mockReactor },
    laserAmplifier_0 = { type = "laserAmplifier", obj = mockLaser },
    redstone_relay_0 = { type = "redstone_relay", obj = mockRelay },
})

local rhw = ReactorHW.new({}, rPeriph)
local rFound = rhw:discover()
assertEq(rFound.reactor, "fusionReactorLogicAdapter_0", "ReactorHW should discover fusion adapter")
assertEq(rFound.laser, "laserAmplifier_0", "ReactorHW should discover laser amplifier")
rhw:initLaserSafety()
assertEq(mockLaser.getRedstoneMode(), "HIGH", "Laser should start in HIGH hold mode")

local rRead = rhw:read()
assertTrue(rRead.formed and rRead.hohlraumReady and rRead.laserReady, "ReactorHW read should reflect ready state")
assertEq(rRead.waterPct, nil, "Air-cooled reactor waterPct must be nil (not NaN)")

-- Fire laser directly via software redstone mode
rhw:applyActions({ setInjectionRate = 4, fireLaser = true, holdLaser = false })
assertEq(mockReactor.getInjectionRate(), 4, "ReactorHW should apply injection rate")
assertTrue(mockReactor.isIgnited(), "Firing mock laser should ignite mock reactor")
rhw:applyActions({ fireLaser = false, holdLaser = true })
assertEq(mockLaser.getRedstoneMode(), "HIGH", "Laser should return to HIGH hold mode")

-- FacilityHW integration (Boiler + Turbine + Matrix + Ultimate Chemical Tanks + Separator + SNA)
local mockBoiler = MockMek.newBoiler()
local mockTurbine = MockMek.newTurbine()
local mockMatrix = MockMek.newInductionMatrix()
local mockDeutTank = MockMek.newChemicalTank("mekanismgenerators:deuterium", 4096000, 8192000)
local mockTritTank = MockMek.newChemicalTank("mekanismgenerators:tritium", 2048000, 8192000)
local mockSep = MockMek.newElectrolyticSeparator()
local mockSna = MockMek.newSolarNeutronActivator()

local fPeriph = makeMockPeriphApi({
    boilerValve_0 = { type = "boilerValve", obj = mockBoiler },
    turbineValve_0 = { type = "turbineValve", obj = mockTurbine },
    inductionPort_0 = { type = "inductionPort", obj = mockMatrix },
    ultimateChemicalTank_0 = { type = "ultimateChemicalTank", obj = mockDeutTank },
    ultimateChemicalTank_1 = { type = "ultimateChemicalTank", obj = mockTritTank },
    electrolyticSeparator_0 = { type = "electrolyticSeparator", obj = mockSep },
    solarNeutronActivator_0 = { type = "solarNeutronActivator", obj = mockSna },
})

local fhw = FacilityHW.new({}, fPeriph)
local fFound = fhw:discover()
assertEq(fFound.turbines, 1, "FacilityHW should discover 1 turbine")
assertEq(fFound.chemTanks, 2, "FacilityHW should discover 2 ultimateChemicalTanks")
assertEq(fFound.snas, 1, "FacilityHW should discover 1 SNA")

local pRead = fhw:readPower()
assertTrue(pRead.boiler.formed and pRead.turbine.formed and pRead.matrix.formed, "Power multiblocks should be formed")
assertEq(pRead.matrix.netJ, 40000000, "Matrix netJ should equal lastInput - lastOutput")
local okDump, _ = fhw:setTurbineDumpMode(Protocol.DUMP_MODE.DUMPING_EXCESS)
assertTrue(okDump and mockTurbine.getDumpingMode() == Protocol.DUMP_MODE.DUMPING_EXCESS, "Turbine dump mode should update")

local fuelRead = fhw:readFuel()
assertEq(fuelRead.deuteriumPct, 0.5, "Deuterium tank should be 50%")
assertEq(fuelRead.tritiumPct, 0.25, "Tritium tank should be 25%")
assertEq(fuelRead.separators.active, 1, "1 Electrolytic Separator should be active")
assertEq(fuelRead.snas.sunlit, 1, "1 Solar Neutron Activator should be sunlit")
assertEq(fuelRead.snas.productionRate, 4, "SNA production rate should match")

-- =========================================================================
-- STAGE 3 TESTS: LaserHW (Energy Cubes + Prep) & All 4 Control Center HMIs
-- =========================================================================

-- 10. Split LaserHW (final amplifier computer) & LaserCubesHW (energy cubes computer)
local mockLaser2 = MockMek.newLaserAmplifier({ energy = 200000000 }) -- 80 MFE (not ready)
local mockCube1 = MockMek.newEnergyCube()
local mockCube2 = MockMek.newEnergyCube()
local mockCube3 = MockMek.newEnergyCube()

local lPeriph = makeMockPeriphApi({
    laserAmplifier_2 = { type = "laserAmplifier", obj = mockLaser2 },
})
local cPeriph = makeMockPeriphApi({
    ultimateEnergyCube_0 = { type = "ultimateEnergyCube", obj = mockCube1 },
    ultimateEnergyCube_1 = { type = "ultimateEnergyCube", obj = mockCube2 },
    ultimateEnergyCube_2 = { type = "ultimateEnergyCube", obj = mockCube3 },
})

local lhw = LaserHW.new({}, lPeriph)
local lFound = lhw:discover()
assertEq(lFound.laser, "laserAmplifier_2", "LaserHW should discover final laser amplifier")
lhw:initSafety()
assertEq(mockLaser2.getRedstoneMode(), "HIGH", "Laser amplifier must start HELD (HIGH)")

local chw = LaserCubesHW.new({}, cPeriph)
local cFound = chw:discover()
assertEq(cFound.cubes, 3, "LaserCubesHW should discover 3 ultimateEnergyCubes")
chw:initSafety()
assertEq(mockCube1.getRedstoneMode(), "HIGH", "Energy cubes must start OFF (HIGH)")

-- Enable PREP on cubes computer -> cubes switch to DISABLED (energy flows to 9 emitters)
chw:setPrepEnabled(true)
assertEq(mockCube1.getRedstoneMode(), "DISABLED", "PREP ON must enable Energy Cube 1")
assertEq(mockCube3.getRedstoneMode(), "DISABLED", "PREP ON must enable Energy Cube 3")
local lReadLow = lhw:read()
assertTrue(not lReadLow.laserReady, "Laser at 80 MFE must not be ready")
local cReadOn = chw:read()
assertTrue(cReadOn.cubesEnabled, "cubesEnabled must be true during prep")

-- Charge reaches 400 MFE (1 GJ) on amplifier computer -> laserReady == true
mockLaser2._state.energy = 1000000000
local lReadReady = lhw:read()
assertTrue(lReadReady.laserReady, "Laser at 400 MFE (1 GJ) must be READY")
chw:setPrepEnabled(false)
assertEq(mockCube2.getRedstoneMode(), "HIGH", "PREP OFF must disable Energy Cubes")

-- 11. Console 1: ui_reactor (2x2 = 39x26) PREP -> READY/START -> ON workflow (split laser + laser_cubes)
local uiState = HMIBase.newState(5000)
local nowT = 10000
uiState.watchdog:touch(Protocol.SUBSYSTEM.REACTOR, nowT)
uiState.watchdog:touch(Protocol.SUBSYSTEM.LASER, nowT)
uiState.watchdog:touch(Protocol.SUBSYSTEM.LASER_CUBES, nowT)
uiState.watchdog:touch(Protocol.SUBSYSTEM.POWER, nowT)
uiState.watchdog:touch(Protocol.SUBSYSTEM.FUEL, nowT)

uiState.reactor = {
    formed = true, ignited = false, plasmaTemp = 329, caseTemp = 329,
    productionJ = 0, injectionRate = 0, hohlraumReady = true,
    deuteriumAmount = 500, deuteriumCap = 1000, tritiumAmount = 500, tritiumCap = 1000,
    mode = Protocol.MODE.MANUAL, estop = false, severity = "OK", alarms = {},
}
uiState.laser = {
    connected = true, laserEnergyJ = 200000000, laserReadyJoules = 1000000000,
    laserPct = 0.2, laserReady = false,
}
uiState.laser_cubes = {
    connected = true, prepping = false, cubesEnabled = false, energyCubesCount = 3,
}
uiState.power = pRead
uiState.fuel = fuelRead

local lastCmdSent = nil
local function mockSendCmd(cmd, args)
    lastCmdSent = { cmd = cmd, args = args }
end

local function findHitbox(hbList, targetAction)
    for _, item in ipairs(hbList.list) do
        if item.action == targetAction then return item end
    end
    return nil
end

local rSurf = MockSurface.new(39, 26)
local rWin = window.create(rSurf, 1, 1, 39, 26, false)
local rHb = UI.Hitboxes.new()

-- Phase A: Reactor OFF, Laser < 400 MFE -> PREP LASER button shown, START hidden!
rHb:clear()
UIReactor.render(rWin, uiState, rHb, nowT)
local prepBtn = findHitbox(rHb, "PREP_START")
assertTrue(prepBtn ~= nil, "ui_reactor must show PREP_START when OFF and laser < 400 MFE")
assertTrue(findHitbox(rHb, "IGNITE") == nil, "ui_reactor must NOT show IGNITE before prep complete")
UIReactor.onAction(prepBtn.action, prepBtn.payload, uiState, mockSendCmd, nowT)
assertEq(lastCmdSent.cmd, Protocol.CMD.PREP_LASER, "Clicking PREP must send PREP_LASER")
assertEq(lastCmdSent.args.active, true, "PREP_START must send active=true")

-- Phase B: Prepping in progress on laser_cubes_plc -> CANCEL PREP shown
uiState.laser_cubes.prepping = true
uiState.laser_cubes.cubesEnabled = true
rHb:clear()
UIReactor.render(rWin, uiState, rHb, nowT)
assertTrue(findHitbox(rHb, "PREP_STOP") ~= nil, "ui_reactor must show PREP_STOP while prepping")

-- Phase C: Prep complete (>= 400 MFE on laser_plc, cubes auto-off) -> START REACTOR button appears!
uiState.laser_cubes.prepping = false
uiState.laser_cubes.cubesEnabled = false
uiState.laser.laserEnergyJ = 1000000000
uiState.laser.laserPct = 1.0
uiState.laser.laserReady = true
rHb:clear()
UIReactor.render(rWin, uiState, rHb, nowT)
local startBtn = findHitbox(rHb, "IGNITE")
assertTrue(startBtn ~= nil, "ui_reactor must show IGNITE once laser reaches 400 MFE")
UIReactor.onAction(startBtn.action, startBtn.payload, uiState, mockSendCmd, nowT)
assertEq(lastCmdSent.cmd, Protocol.CMD.IGNITE, "Clicking START REACTOR must send IGNITE")

-- Phase D: Reactor ON -> STOP REACTOR & TOGGLE_MODE shown
uiState.reactor.ignited = true
uiState.reactor.injectionRate = 4
rHb:clear()
UIReactor.render(rWin, uiState, rHb, nowT)
assertTrue(findHitbox(rHb, "SHUTDOWN") ~= nil, "ui_reactor must show SHUTDOWN when ignited")
assertTrue(findHitbox(rHb, "TOGGLE_MODE") ~= nil, "ui_reactor must show TOGGLE_MODE when ignited")

-- 12. Console 2: ui_power (3x1 horizontal = 57x10) - Boiler mode & Direct Water-Cooled Reactor mode
local pSurf = MockSurface.new(57, 10)
local pWin = window.create(pSurf, 1, 1, 57, 10, false)
local pHb = UI.Hitboxes.new()
UIPower.render(pWin, uiState, pHb, nowT)
local dumpBtn = findHitbox(pHb, "DUMP")
assertTrue(dumpBtn ~= nil, "ui_power must render turbine dump mode buttons")
UIPower.onAction(dumpBtn.action, dumpBtn.payload, uiState, mockSendCmd, nowT)
assertEq(lastCmdSent.cmd, Protocol.CMD.SET_TURBINE_DUMP_MODE, "Dump button must send SET_TURBINE_DUMP_MODE")

-- Direct water-cooled Fusion Reactor -> Turbine (no boiler)
uiState.power.boiler.connected = false
uiState.reactor.activeCooled = true
uiState.reactor.waterCap = 2000000
uiState.reactor.waterPct = 0.85
uiState.reactor.steamCap = 2000000
uiState.reactor.steamPct = 0.10
pHb:clear()
UIPower.render(pWin, uiState, pHb, nowT)
assertTrue(findHitbox(pHb, "DUMP") ~= nil, "ui_power direct reactor-steam mode must render cleanly")
uiState.power.boiler.connected = true

-- 13. Console 3: ui_fuel (3x1 horizontal = 57x10)
local fSurf = MockSurface.new(57, 10)
local fWin = window.create(fSurf, 1, 1, 57, 10, false)
local fHb = UI.Hitboxes.new()
UIFuel.render(fWin, uiState, fHb, nowT)
assertTrue(true, "ui_fuel rendered cleanly at 57x10")

-- 14. Console 4: ui_overview (2x2 = 39x26) + 2-tap guarded MASTER E-STOP
local oSurf = MockSurface.new(39, 26)
local oWin = window.create(oSurf, 1, 1, 39, 26, false)
local oHb = UI.Hitboxes.new()
UIOverview.render(oWin, uiState, oHb, nowT)
local armBtn = findHitbox(oHb, "ESTOP_ARM")
assertTrue(armBtn ~= nil, "ui_overview must render ESTOP_ARM button")
lastCmdSent = nil
UIOverview.onAction("ESTOP_ARM", {}, uiState, mockSendCmd, nowT)
assertTrue(lastCmdSent == nil, "First tap on MASTER E-STOP must arm, not immediately fire")
oHb:clear()
UIOverview.render(oWin, uiState, oHb, nowT + 500)
local confBtn = findHitbox(oHb, "ESTOP_CONFIRM")
assertTrue(confBtn ~= nil, "Second render within 4s must show ESTOP_CONFIRM")
UIOverview.onAction("ESTOP_CONFIRM", {}, uiState, mockSendCmd, nowT + 500)
assertEq(lastCmdSent.cmd, Protocol.CMD.EMERGENCY_STOP, "Confirm tap must send EMERGENCY_STOP")

-- 15. Multi-RTU Aggregation (unlimited facility_rtu nodes across locations)
local mergedFuel = Protocol.mergeFuel({
    rtu_tanks = {
        deuteriumAmount = 4096000, deuteriumCap = 8192000, deuteriumTanks = 1,
        tritiumAmount = 2048000, tritiumCap = 8192000, tritiumTanks = 1,
        separators = { count = 2, active = 2, heavyWaterAmount = 48000, energyUsageJ = 1600 },
        snas = { count = 0, sunlit = 0, productionRate = 0, peakProductionRate = 0, lithiumAmount = 0 },
    },
    rtu_remote_snas = {
        deuteriumAmount = 0, deuteriumCap = 0, deuteriumTanks = 0,
        tritiumAmount = 4096000, tritiumCap = 8192000, tritiumTanks = 1,
        separators = { count = 0, active = 0, heavyWaterAmount = 0, energyUsageJ = 0 },
        snas = { count = 4, sunlit = 4, productionRate = 16, peakProductionRate = 32, lithiumAmount = 40000 },
    },
})
assertEq(mergedFuel.deuteriumTanks, 1, "Merged Deuterium tanks")
assertEq(mergedFuel.tritiumTanks, 2, "Merged Tritium tanks across 2 RTUs")
assertEq(mergedFuel.tritiumAmount, 6144000, "Merged Tritium amount across 2 RTUs")
assertEq(mergedFuel.tritiumPct, 6144000 / 16384000, "Merged Tritium percentage")
assertEq(mergedFuel.separators.active, 2, "Merged active Separators from RTU 1")
assertEq(mergedFuel.snas.sunlit, 4, "Merged sunlit SNAs from remote RTU 2")
assertEq(mergedFuel.snas.productionRate, 16, "Merged SNA production rate from remote RTU 2")

local mergedPower = Protocol.mergePower({
    rtu_boiler_matrix = {
        boiler = { connected = true, formed = true, temp = 500, boilRate = 100000, waterPct = 0.8, steamPct = 0.1 },
        turbine = { connected = false, count = 0, formed = false },
        matrix = { connected = true, formed = true, energyJ = 5e15, maxEnergyJ = 1e16, filledPct = 0.5, netJ = 2e7 },
    },
    rtu_turbines = {
        boiler = { connected = false, formed = false },
        turbine = { connected = true, count = 2, formed = true, productionJ = 8e7, maxProductionJ = 2e8, flowRate = 2e5, maxFlowRate = 2e7, steamAmount = 1e6, steamCap = 5e8, dumpMode = Protocol.DUMP_MODE.DUMPING_EXCESS },
        matrix = { connected = false, formed = false },
    },
})
assertTrue(mergedPower.boiler.formed and mergedPower.matrix.formed and mergedPower.turbine.formed, "Merged Power multiblocks")
assertEq(mergedPower.turbine.count, 2, "Merged turbine count")
assertEq(mergedPower.turbine.dumpMode, Protocol.DUMP_MODE.DUMPING_EXCESS, "Merged turbine dump mode")

-- 16. Verify tools/install.lua compiles cleanly under Lua 5.2
local installPath = fs.exists("/repo/tools/install.lua") and "/repo/tools/install.lua" or "tools/install.lua"
local fn, loadErr = loadfile(installPath)
assertTrue(fn ~= nil, "tools/install.lua syntax check failed: " .. tostring(loadErr))

print(string.format("ALL STAGE 1 + 2 + 3 TESTS PASSED! (%d assertions)", passed))
