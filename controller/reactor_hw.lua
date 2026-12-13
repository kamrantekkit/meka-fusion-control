-- controller/reactor_hw.lua
-- pcall-guarded hardware wrapper for reactor_plc (MC 1.21 Mekanism + CC: Tweaked).
-- Verified against docs/mods/mekanism-1.21.md (probe_dump.json).

local Protocol = require("common.protocol")

local M = {}

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then
        return nil, false
    end
    local ok, res = pcall(obj[method], ...)
    if not ok then
        return nil, false
    end
    return res, true
end

local function safeNum(val, fallback)
    if type(val) == "number" and val == val and val ~= math.huge and val ~= -math.huge then
        return val
    end
    return fallback or 0
end

local function chemAmount(tbl)
    if type(tbl) == "table" then
        return safeNum(tbl.amount, 0), tbl.name or "mekanism:empty"
    end
    return 0, "mekanism:empty"
end

function M.new(cfg, periphApi)
    cfg = cfg or {}
    local P = periphApi or peripheral

    local self = {
        cfg = cfg,
        reactorName = nil,
        laserName = nil,
        relayName = nil,
        reactor = nil,
        laser = nil,
        relay = nil,
        lastLaserMode = nil,
    }

    local function findByTypeOrName(configuredName, targetType)
        if configuredName and configuredName ~= "" then
            local wrapped = P.wrap(configuredName)
            if wrapped then return configuredName, wrapped end
        end
        for _, name in ipairs(P.getNames()) do
            if P.hasType and P.hasType(name, targetType) then
                return name, P.wrap(name)
            elseif P.getType and P.getType(name) == targetType then
                return name, P.wrap(name)
            end
        end
        return nil, nil
    end

    function self:discover()
        self.reactorName, self.reactor = findByTypeOrName(self.cfg.reactorPeripheral, "fusionReactorLogicAdapter")
        self.laserName, self.laser = findByTypeOrName(self.cfg.laserPeripheral, "laserAmplifier")
        self.relayName, self.relay = findByTypeOrName(self.cfg.relayPeripheral, "redstone_relay")
        return {
            reactor = self.reactorName,
            laser = self.laserName,
            relay = self.relayName,
        }
    end

    --- Configure laser amplifier hardware minThreshold (1 GJ = 400 MFE) & hold mode on startup.
    function self:initLaserSafety()
        if not self.laser then return false end
        local thresh = self.cfg.laserReadyJoules or Protocol.LASER_READY_JOULES
        safeCall(self.laser, "setMinThreshold", thresh)
        safeCall(self.laser, "setRedstoneMode", "HIGH")
        self.lastLaserMode = "HIGH"
        return true
    end

    function self:read()
        if not self.reactor or not self.laser then
            self:discover()
        end

        local data = {
            connected = self.reactor ~= nil,
            formed = false,
            ignited = false,
            activeCooled = false,
            plasmaTemp = 0,
            caseTemp = 0,
            ignitionTemp = 100000000,
            injectionRate = 0,
            minInjectionRate = 2,
            productionJ = 0,
            passiveGenJ = 0,
            hohlraumReady = false,
            hohlraumName = "minecraft:air",
            deuteriumAmount = 0,
            deuteriumCap = 1000,
            tritiumAmount = 0,
            tritiumCap = 1000,
            dtFuelAmount = 0,
            dtFuelCap = 1000,
            waterAmount = 0,
            waterCap = 0,
            waterPct = nil,
            steamAmount = 0,
            steamCap = 0,
            steamPct = nil,
            laserConnected = self.laser ~= nil,
            laserEnergyJ = 0,
            laserMaxEnergyJ = 5000000000,
            laserPct = 0,
            laserReady = false,
            laserRedstoneMode = "UNKNOWN",
        }

        if self.reactor then
            local formed, ok = safeCall(self.reactor, "isFormed")
            if not ok then
                self.reactor = nil
                data.connected = false
            else
                data.formed = formed == true
                data.ignited = safeCall(self.reactor, "isIgnited") == true
                data.waterCap = safeNum(safeCall(self.reactor, "getWaterCapacity"), 0)
                data.steamCap = safeNum(safeCall(self.reactor, "getSteamCapacity"), 0)
                local logicActive = safeCall(self.reactor, "isActiveCooledLogic") == true
                data.activeCooled = logicActive or (data.waterCap > 0) or (data.steamCap > 0)

                data.plasmaTemp = safeNum(safeCall(self.reactor, "getPlasmaTemperature"), 0)
                data.caseTemp = safeNum(safeCall(self.reactor, "getCaseTemperature"), 0)
                data.ignitionTemp = safeNum(safeCall(self.reactor, "getIgnitionTemperature", data.activeCooled), 100000000)
                data.injectionRate = safeNum(safeCall(self.reactor, "getInjectionRate"), 0)
                data.minInjectionRate = safeNum(safeCall(self.reactor, "getMinInjectionRate", data.activeCooled), 2)
                data.productionJ = safeNum(safeCall(self.reactor, "getProductionRate"), 0)
                data.passiveGenJ = safeNum(safeCall(self.reactor, "getPassiveGeneration", data.activeCooled), 0)

                local hohl = safeCall(self.reactor, "getHohlraum")
                if type(hohl) == "table" then
                    data.hohlraumName = hohl.name or "minecraft:air"
                    data.hohlraumReady = (safeNum(hohl.count, 0) > 0) and (data.hohlraumName ~= "minecraft:air")
                end

                data.deuteriumAmount = chemAmount(safeCall(self.reactor, "getDeuterium"))
                data.deuteriumCap = safeNum(safeCall(self.reactor, "getDeuteriumCapacity"), 1000)
                data.tritiumAmount = chemAmount(safeCall(self.reactor, "getTritium"))
                data.tritiumCap = safeNum(safeCall(self.reactor, "getTritiumCapacity"), 1000)
                data.dtFuelAmount = chemAmount(safeCall(self.reactor, "getDTFuel"))
                data.dtFuelCap = safeNum(safeCall(self.reactor, "getDTFuelCapacity"), 1000)

                -- Guard air-cooled reactors where waterCap/steamCap == 0 (avoids NaN)
                if data.waterCap > 0 then
                    data.waterAmount = chemAmount(safeCall(self.reactor, "getWater"))
                    data.waterPct = data.waterAmount / data.waterCap
                end
                if data.steamCap > 0 then
                    data.steamAmount = chemAmount(safeCall(self.reactor, "getSteam"))
                    data.steamPct = data.steamAmount / data.steamCap
                end
            end
        end

        if self.laser then
            local energy, ok = safeCall(self.laser, "getEnergy")
            if not ok then
                self.laser = nil
                data.laserConnected = false
            else
                local readyThresh = self.cfg.laserReadyJoules or Protocol.LASER_READY_JOULES
                data.laserEnergyJ = safeNum(energy, 0)
                data.laserMaxEnergyJ = safeNum(safeCall(self.laser, "getMaxEnergy"), 5000000000)
                data.laserPct = data.laserMaxEnergyJ > 0 and (data.laserEnergyJ / data.laserMaxEnergyJ) or 0
                data.laserReady = data.laserEnergyJ >= readyThresh
                data.laserRedstoneMode = safeCall(self.laser, "getRedstoneMode") or "UNKNOWN"
            end
        end

        return data
    end

    function self:applyActions(actions)
        if not actions then return end

        if actions.setInjectionRate ~= nil and self.reactor then
            local clamped = Protocol.clampInjectionRate(actions.setInjectionRate)
            safeCall(self.reactor, "setInjectionRate", clamped)
        end

        -- Laser fire/hold control: default direct software mode (DISABLED = fire, HIGH = hold)
        -- Optional config fireViaRelay = true uses redstone_relay pulse instead.
        if self.cfg.fireViaRelay and self.relay and self.cfg.laserRelaySide then
            safeCall(self.relay, "setOutput", self.cfg.laserRelaySide, actions.fireLaser == true)
        elseif self.laser then
            local targetMode = actions.fireLaser and "DISABLED" or "HIGH"
            if self.lastLaserMode ~= targetMode then
                if safeCall(self.laser, "setRedstoneMode", targetMode) ~= nil or true then
                    self.lastLaserMode = targetMode
                end
            end
        end

        -- Optional physical emergency fuel-cut relay
        if self.relay and self.cfg.fuelCutRelaySide then
            safeCall(self.relay, "setOutput", self.cfg.fuelCutRelaySide, actions.fuelCutRelay == true)
        end
    end

    --- Fail-safe state on boot or Ctrl+T shutdown.
    function self:applySafeState(keepIgnitedOnBoot)
        if not keepIgnitedOnBoot and self.reactor then
            safeCall(self.reactor, "setInjectionRate", 0)
        end
        if self.laser then
            safeCall(self.laser, "setRedstoneMode", "HIGH")
            self.lastLaserMode = "HIGH"
        end
        if self.relay and self.cfg.laserRelaySide then
            safeCall(self.relay, "setOutput", self.cfg.laserRelaySide, false)
        end
        if self.relay and self.cfg.fuelCutRelaySide then
            safeCall(self.relay, "setOutput", self.cfg.fuelCutRelaySide, not keepIgnitedOnBoot)
        end
    end

    return self
end

return M
