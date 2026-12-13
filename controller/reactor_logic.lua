-- controller/reactor_logic.lua
-- Pure Lua 5.2 control logic for reactor_plc (no live peripheral dependencies).
-- Implements:
--   1. Guided Ignition FSM (pre-flight check -> laser fire -> ignition verification)
--   2. Auto-Load Throttler (battery hysteresis + anti-flameout idle + fuel floor protection)
--   3. Safety & SCADA Alarm Evaluator
--   4. Fail-Safe E-STOP handling

local Protocol = require("common.protocol")

local M = {}

M.DEFAULT_CFG = {
    laserReadyJoules = Protocol.LASER_READY_JOULES, -- 1 GJ = 400 MFE
    startupInjectionRate = 2,
    firePulseMs = 500,
    verifyTimeoutMs = 5000,
    autoHighPct = 0.90,      -- Drop to anti-flameout idle (2 mB/t) above 90% battery
    autoLowPct = 0.40,       -- Full auto rate below 40% battery
    autoMinRate = 2,         -- Minimum ignited rate (never 0 in AUTO so hohlraum isn't wasted)
    autoMaxRate = 20,        -- Configurable max auto rate (even 2..98)
    minFuelPct = 0.15,       -- Throttle to idle + warn below 15% Deuterium or Tritium
    critFuelPct = 0.05,      -- CRITICAL alert below 5% Deuterium or Tritium
    boilerWaterWarnPct = 0.25,
    boilerSteamWarnPct = 0.90,
    turbineFlowWarnPct = 0.95,
}

local function mergeDefaults(opts)
    local cfg = {}
    for k, v in pairs(M.DEFAULT_CFG) do
        cfg[k] = v
    end
    if type(opts) == "table" then
        for k, v in pairs(opts) do
            cfg[k] = v
        end
    end
    cfg.startupInjectionRate = math.max(2, Protocol.clampInjectionRate(cfg.startupInjectionRate))
    cfg.autoMinRate = math.max(2, Protocol.clampInjectionRate(cfg.autoMinRate))
    cfg.autoMaxRate = math.max(cfg.autoMinRate, Protocol.clampInjectionRate(cfg.autoMaxRate))
    return cfg
end

function M.new(opts)
    local cfg = mergeDefaults(opts)
    local self = {
        cfg = cfg,
        mode = Protocol.MODE.MANUAL,
        estop = false,
        igniteState = Protocol.IGNITE_STATE.IDLE,
        igniteMessage = "",
        igniteTimerStartMs = 0,
        manualTargetRate = nil,
    }

    --- Check all pre-flight conditions before allowing ignition.
    function self:checkPreFlight(reactor, fuel)
        reactor = reactor or {}
        fuel = fuel or {}

        local checks = {
            formed = reactor.formed == true,
            hohlraum = reactor.hohlraumReady == true,
            laserReady = (tonumber(reactor.laserEnergyJ) or 0) >= self.cfg.laserReadyJoules,
            hasDeuterium = ((tonumber(reactor.deuteriumAmount) or 0) > 0)
                or ((tonumber(fuel.deuteriumAmount) or 0) > 0),
            hasTritium = ((tonumber(reactor.tritiumAmount) or 0) > 0)
                or ((tonumber(fuel.tritiumAmount) or 0) > 0),
            hasDT = (tonumber(reactor.dtFuelAmount) or 0) > 0,
        }
        checks.fuelReady = checks.hasDT or (checks.hasDeuterium and checks.hasTritium)

        if not checks.formed then
            return false, "Reactor multiblock not formed", checks
        end
        if not checks.hohlraum then
            return false, "No Hohlraum loaded in reactor", checks
        end
        if not checks.laserReady then
            return false, "Final Laser Amplifier below 400 MFE", checks
        end
        if not checks.fuelReady then
            return false, "Missing Deuterium or Tritium fuel", checks
        end
        return true, "Pre-flight checks passed", checks
    end

    --- Request guided ignition sequence.
    function self:requestIgnite(reactor, fuel, nowMs)
        if reactor and reactor.ignited then
            self.igniteState = Protocol.IGNITE_STATE.IGNITED
            self.igniteMessage = "Reactor already ignited"
            return true, self.igniteMessage
        end

        local ok, reason = self:checkPreFlight(reactor, fuel)
        if not ok then
            self.igniteState = Protocol.IGNITE_STATE.FAILED
            self.igniteMessage = reason
            return false, reason
        end

        self.estop = false
        self.igniteState = Protocol.IGNITE_STATE.FIRING
        self.igniteMessage = "Firing final Laser Amplifier..."
        self.igniteTimerStartMs = nowMs or 0
        self.manualTargetRate = self.cfg.startupInjectionRate
        return true, self.igniteMessage
    end

    --- Request normal shutdown (sets rate 0, clears E-STOP latch).
    function self:requestShutdown()
        self.estop = false
        self.mode = Protocol.MODE.MANUAL
        self.igniteState = Protocol.IGNITE_STATE.IDLE
        self.igniteMessage = "Shutdown requested"
        self.manualTargetRate = 0
        return true, "Reactor shutdown initiated"
    end

    --- Trigger fail-safe E-STOP.
    function self:triggerEstop(reason)
        self.estop = true
        self.mode = Protocol.MODE.MANUAL
        self.igniteState = Protocol.IGNITE_STATE.IDLE
        self.igniteMessage = reason or "EMERGENCY STOP"
        self.manualTargetRate = 0
        return true, self.igniteMessage
    end

    function self:setMode(newMode)
        if newMode ~= Protocol.MODE.MANUAL and newMode ~= Protocol.MODE.AUTO then
            return false, "Invalid mode: " .. tostring(newMode)
        end
        if self.estop and newMode == Protocol.MODE.AUTO then
            return false, "Cannot enter AUTO while E-STOP is active"
        end
        self.mode = newMode
        return true, "Mode set to " .. newMode
    end

    function self:setManualRate(rate)
        local clamped = Protocol.clampInjectionRate(rate)
        if self.estop and clamped > 0 then
            return false, "Cannot raise injection rate while E-STOP is active"
        end
        self.mode = Protocol.MODE.MANUAL
        self.manualTargetRate = clamped
        return true, "Injection rate set to " .. tostring(clamped)
    end

    function self:setAutoThresholds(args)
        if type(args) ~= "table" then return false, "Invalid args" end
        if type(args.highPct) == "number" then
            self.cfg.autoHighPct = math.max(0.2, math.min(0.99, args.highPct))
        end
        if type(args.lowPct) == "number" then
            self.cfg.autoLowPct = math.max(0.05, math.min(self.cfg.autoHighPct - 0.05, args.lowPct))
        end
        if type(args.minFuelPct) == "number" then
            self.cfg.minFuelPct = math.max(0.01, math.min(0.5, args.minFuelPct))
        end
        if type(args.maxAutoRate) == "number" then
            self.cfg.autoMaxRate = math.max(self.cfg.autoMinRate, Protocol.clampInjectionRate(args.maxAutoRate))
        end
        return true, "Auto thresholds updated"
    end

    --- Compute desired even injection rate when in AUTO-LOAD mode.
    function self:computeAutoRate(power, fuel)
        local minRate = self.cfg.autoMinRate
        local maxRate = self.cfg.autoMaxRate

        -- Fuel floor protection: drop to anti-flameout idle if either tank is low
        if fuel then
            local dPct = tonumber(fuel.deuteriumPct)
            local tPct = tonumber(fuel.tritiumPct)
            if (dPct and dPct < self.cfg.minFuelPct) or (tPct and tPct < self.cfg.minFuelPct) then
                return minRate, "FUEL_FLOOR"
            end
        end

        local battPct = power and power.matrix and tonumber(power.matrix.filledPct)
        if not battPct then
            return minRate, "NO_MATRIX_DATA"
        end

        if battPct >= self.cfg.autoHighPct then
            return minRate, "BATTERY_FULL_IDLE"
        end
        if battPct <= self.cfg.autoLowPct then
            return maxRate, "BATTERY_LOW_MAX"
        end

        -- Linear interpolation between autoLowPct (maxRate) and autoHighPct (minRate)
        local span = self.cfg.autoHighPct - self.cfg.autoLowPct
        if span <= 0 then
            return minRate, "INVALID_SPAN"
        end
        local ratio = (self.cfg.autoHighPct - battPct) / span
        local raw = minRate + ratio * (maxRate - minRate)
        return math.max(minRate, Protocol.clampInjectionRate(raw)), "PROPORTIONAL"
    end

    --- Evaluate alarms and overall severity across Reactor, Power (Boiler/Turbine/Matrix), and Fuel.
    function self:evaluateAlarms(reactor, power, fuel)
        reactor = reactor or {}
        power = power or {}
        fuel = fuel or {}

        local alarms = {}
        local severity = Protocol.SEVERITY.OK

        local function raise(flag, sev)
            alarms[flag] = true
            if sev == Protocol.SEVERITY.CRITICAL then
                severity = Protocol.SEVERITY.CRITICAL
            elseif sev == Protocol.SEVERITY.WARN and severity == Protocol.SEVERITY.OK then
                severity = Protocol.SEVERITY.WARN
            end
        end

        if self.estop then
            raise(Protocol.ALARM.ESTOP_ACTIVE, Protocol.SEVERITY.CRITICAL)
        end
        if reactor.formed == false then
            raise(Protocol.ALARM.REACTOR_UNFORMED, Protocol.SEVERITY.CRITICAL)
        end
        if not reactor.ignited then
            if reactor.hohlraumReady == false then
                raise(Protocol.ALARM.NO_HOHLRAUM, Protocol.SEVERITY.WARN)
            end
            if (tonumber(reactor.laserEnergyJ) or 0) < self.cfg.laserReadyJoules then
                raise(Protocol.ALARM.LASER_CHARGING, Protocol.SEVERITY.WARN)
            end
        end

        if fuel.deuteriumPct ~= nil then
            if fuel.deuteriumPct < self.cfg.critFuelPct then
                raise(Protocol.ALARM.LOW_DEUTERIUM, Protocol.SEVERITY.CRITICAL)
            elseif fuel.deuteriumPct < self.cfg.minFuelPct then
                raise(Protocol.ALARM.LOW_DEUTERIUM, Protocol.SEVERITY.WARN)
            end
        end
        if fuel.tritiumPct ~= nil then
            if fuel.tritiumPct < self.cfg.critFuelPct then
                raise(Protocol.ALARM.LOW_TRITIUM, Protocol.SEVERITY.CRITICAL)
            elseif fuel.tritiumPct < self.cfg.minFuelPct then
                raise(Protocol.ALARM.LOW_TRITIUM, Protocol.SEVERITY.WARN)
            end
        end

        if power.boiler and power.boiler.formed then
            if power.boiler.waterPct ~= nil and power.boiler.waterPct < self.cfg.boilerWaterWarnPct then
                raise(Protocol.ALARM.BOILER_WATER_LOW, Protocol.SEVERITY.WARN)
            end
            if power.boiler.steamPct ~= nil and power.boiler.steamPct >= self.cfg.boilerSteamWarnPct then
                raise(Protocol.ALARM.BOILER_STEAM_FULL, Protocol.SEVERITY.WARN)
            end
        elseif reactor.activeCooled then
            if reactor.waterPct ~= nil and reactor.waterPct < self.cfg.boilerWaterWarnPct then
                raise(Protocol.ALARM.BOILER_WATER_LOW, Protocol.SEVERITY.WARN)
            end
            if reactor.steamPct ~= nil and reactor.steamPct >= self.cfg.boilerSteamWarnPct then
                raise(Protocol.ALARM.BOILER_STEAM_FULL, Protocol.SEVERITY.WARN)
            end
        end

        if power.turbine and power.turbine.formed and power.turbine.maxFlowRate and power.turbine.maxFlowRate > 0 then
            local flowRatio = (power.turbine.flowRate or 0) / power.turbine.maxFlowRate
            if flowRatio >= self.cfg.turbineFlowWarnPct then
                raise(Protocol.ALARM.TURBINE_MAX, Protocol.SEVERITY.WARN)
            end
        end

        if power.matrix and power.matrix.formed and power.matrix.filledPct ~= nil then
            if power.matrix.filledPct >= self.cfg.autoHighPct then
                alarms[Protocol.ALARM.BATTERY_FULL] = true
            end
        end

        return alarms, severity
    end

    --- Single tick evaluation. Returns hardware actions to apply and current status snapshot.
    --- actions = { setInjectionRate = number|nil, fireLaser = boolean, holdLaser = boolean, fuelCutRelay = boolean }
    function self:step(reactor, power, fuel, nowMs)
        reactor = reactor or {}
        nowMs = nowMs or 0

        local actions = {
            setInjectionRate = nil,
            fireLaser = false,
            holdLaser = true,
            fuelCutRelay = false,
        }

        -- 1. E-STOP overrides everything
        if self.estop then
            actions.setInjectionRate = 0
            actions.fireLaser = false
            actions.holdLaser = true
            actions.fuelCutRelay = true
            local alarms, severity = self:evaluateAlarms(reactor, power, fuel)
            return actions, {
                mode = self.mode,
                estop = self.estop,
                igniteState = self.igniteState,
                igniteMessage = self.igniteMessage,
                alarms = alarms,
                severity = severity,
            }
        end

        -- 2. Guided Ignition FSM
        if self.igniteState == Protocol.IGNITE_STATE.FIRING then
            actions.setInjectionRate = self.cfg.startupInjectionRate
            if (nowMs - self.igniteTimerStartMs) < self.cfg.firePulseMs then
                actions.fireLaser = true
                actions.holdLaser = false
            else
                actions.fireLaser = false
                actions.holdLaser = true
                self.igniteState = Protocol.IGNITE_STATE.VERIFYING
                self.igniteTimerStartMs = nowMs
                self.igniteMessage = "Verifying plasma ignition..."
            end
        elseif self.igniteState == Protocol.IGNITE_STATE.VERIFYING then
            actions.setInjectionRate = self.cfg.startupInjectionRate
            if reactor.ignited then
                self.igniteState = Protocol.IGNITE_STATE.IGNITED
                self.igniteMessage = "Reactor ignited"
            elseif (nowMs - self.igniteTimerStartMs) >= self.cfg.verifyTimeoutMs then
                self.igniteState = Protocol.IGNITE_STATE.FAILED
                self.igniteMessage = "Ignition verification timed out"
            end
        else
            -- Sync IDLE / IGNITED with actual hardware state
            if reactor.ignited then
                self.igniteState = Protocol.IGNITE_STATE.IGNITED
            elseif self.igniteState == Protocol.IGNITE_STATE.IGNITED then
                self.igniteState = Protocol.IGNITE_STATE.IDLE
                self.igniteMessage = "Flameout detected"
            end

            -- 3. Rate control (AUTO vs MANUAL)
            if self.mode == Protocol.MODE.AUTO and reactor.ignited then
                local desired = self:computeAutoRate(power, fuel)
                if desired ~= reactor.injectionRate then
                    actions.setInjectionRate = desired
                end
            elseif self.manualTargetRate ~= nil then
                if self.manualTargetRate ~= reactor.injectionRate then
                    actions.setInjectionRate = self.manualTargetRate
                end
                self.manualTargetRate = nil
            end
        end

        local alarms, severity = self:evaluateAlarms(reactor, power, fuel)
        return actions, {
            mode = self.mode,
            estop = self.estop,
            igniteState = self.igniteState,
            igniteMessage = self.igniteMessage,
            alarms = alarms,
            severity = severity,
        }
    end

    return self
end

return M
