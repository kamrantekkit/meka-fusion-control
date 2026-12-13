-- controller/facility_hw.lua
-- pcall-guarded hardware wrapper for facility_rtu (Power: Boiler/Turbine/Matrix + Fuel: Tanks/Separators/SNAs).
-- Verified against docs/mods/mekanism-1.21.md (probe_dump.json).

local M = {}

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then
        return nil, false
    end
    local ok, res = pcall(obj[method], ...)
    if not ok then return nil, false end
    return res, true
end

local function safeNum(val, fallback)
    if type(val) == "number" and val == val and val ~= math.huge and val ~= -math.huge then
        return val
    end
    return fallback or 0
end

local function chemInfo(tbl)
    if type(tbl) == "table" then
        return safeNum(tbl.amount, 0), tostring(tbl.name or "mekanism:empty")
    end
    return 0, "mekanism:empty"
end

local function getTypes(P, name)
    if P.getType then
        local t1, t2 = P.getType(name)
        local list = {}
        if t1 then table.insert(list, t1) end
        if t2 then table.insert(list, t2) end
        return list
    end
    return {}
end

local function hasTypeExact(P, name, target)
    if P.hasType then
        return P.hasType(name, target)
    end
    for _, t in ipairs(getTypes(P, name)) do
        if t == target then return true end
    end
    return false
end

local function isChemicalTank(P, name)
    for _, t in ipairs(getTypes(P, name)) do
        if type(t) == "string" and t:lower():match("chemicaltank$") then
            return true
        end
    end
    return false
end

function M.new(cfg, periphApi)
    cfg = cfg or {}
    local P = periphApi or peripheral

    local self = {
        cfg = cfg,
        boiler = nil,
        matrix = nil,
        turbines = {},
        chemTanks = {},
        separators = {},
        snas = {},
    }

    function self:discover()
        self.boiler = nil
        self.matrix = nil
        self.turbines = {}
        self.chemTanks = {}
        self.separators = {}
        self.snas = {}

        local names = P.getNames()
        table.sort(names)

        for _, name in ipairs(names) do
            if hasTypeExact(P, name, "boilerValve") and not self.boiler then
                self.boiler = { name = name, p = P.wrap(name) }
            elseif hasTypeExact(P, name, "inductionPort") and not self.matrix then
                self.matrix = { name = name, p = P.wrap(name) }
            elseif hasTypeExact(P, name, "turbineValve") then
                table.insert(self.turbines, { name = name, p = P.wrap(name) })
            elseif isChemicalTank(P, name) then
                table.insert(self.chemTanks, { name = name, p = P.wrap(name) })
            elseif hasTypeExact(P, name, "electrolyticSeparator") then
                table.insert(self.separators, { name = name, p = P.wrap(name) })
            elseif hasTypeExact(P, name, "solarNeutronActivator") then
                table.insert(self.snas, { name = name, p = P.wrap(name) })
            end
        end

        return {
            boiler = self.boiler and self.boiler.name or nil,
            matrix = self.matrix and self.matrix.name or nil,
            turbines = #self.turbines,
            chemTanks = #self.chemTanks,
            separators = #self.separators,
            snas = #self.snas,
        }
    end

    function self:readPower()
        local out = {
            boiler = {
                connected = self.boiler ~= nil,
                formed = false,
                temp = 0,
                boilRate = 0,
                maxBoilRate = 0,
                boilCapacity = 0,
                waterAmount = 0,
                waterCap = 0,
                waterPct = 0,
                steamAmount = 0,
                steamCap = 0,
                steamPct = 0,
            },
            turbine = {
                connected = #self.turbines > 0,
                count = #self.turbines,
                formed = false,
                productionJ = 0,
                maxProductionJ = 0,
                flowRate = 0,
                maxFlowRate = 0,
                lastSteamInputRate = 0,
                steamAmount = 0,
                steamCap = 0,
                steamPct = 0,
                energyJ = 0,
                maxEnergyJ = 0,
                energyPct = 0,
                dumpMode = "IDLE",
            },
            matrix = {
                connected = self.matrix ~= nil,
                formed = false,
                energyJ = 0,
                maxEnergyJ = 0,
                filledPct = 0,
                lastInputJ = 0,
                lastOutputJ = 0,
                netJ = 0,
                transferCapJ = 0,
            },
        }

        -- 1. Thermoelectric Boiler
        if self.boiler and self.boiler.p then
            local b = self.boiler.p
            local formed, ok = safeCall(b, "isFormed")
            if ok then
                out.boiler.formed = formed == true
                out.boiler.temp = safeNum(safeCall(b, "getTemperature"), 0)
                out.boiler.boilRate = safeNum(safeCall(b, "getBoilRate"), 0)
                out.boiler.maxBoilRate = safeNum(safeCall(b, "getMaxBoilRate"), 0)
                out.boiler.boilCapacity = safeNum(safeCall(b, "getBoilCapacity"), 0)
                out.boiler.waterAmount = chemInfo(safeCall(b, "getWater"))
                out.boiler.waterCap = safeNum(safeCall(b, "getWaterCapacity"), 0)
                out.boiler.waterPct = safeNum(safeCall(b, "getWaterFilledPercentage"), 0)
                out.boiler.steamAmount = chemInfo(safeCall(b, "getSteam"))
                out.boiler.steamCap = safeNum(safeCall(b, "getSteamCapacity"), 0)
                out.boiler.steamPct = safeNum(safeCall(b, "getSteamFilledPercentage"), 0)
            else
                out.boiler.connected = false
            end
        end

        -- 2. Industrial Turbine(s)
        local anyTurbineFormed = false
        for idx, entry in ipairs(self.turbines) do
            local t = entry.p
            local formed, ok = safeCall(t, "isFormed")
            if ok and formed == true then
                anyTurbineFormed = true
                out.turbine.productionJ = out.turbine.productionJ + safeNum(safeCall(t, "getProductionRate"), 0)
                out.turbine.maxProductionJ = out.turbine.maxProductionJ + safeNum(safeCall(t, "getMaxProduction"), 0)
                out.turbine.flowRate = out.turbine.flowRate + safeNum(safeCall(t, "getFlowRate"), 0)
                out.turbine.maxFlowRate = out.turbine.maxFlowRate + safeNum(safeCall(t, "getMaxFlowRate"), 0)
                out.turbine.lastSteamInputRate = out.turbine.lastSteamInputRate + safeNum(safeCall(t, "getLastSteamInputRate"), 0)
                out.turbine.steamAmount = out.turbine.steamAmount + chemInfo(safeCall(t, "getSteam"))
                out.turbine.steamCap = out.turbine.steamCap + safeNum(safeCall(t, "getSteamCapacity"), 0)
                out.turbine.energyJ = out.turbine.energyJ + safeNum(safeCall(t, "getEnergy"), 0)
                out.turbine.maxEnergyJ = out.turbine.maxEnergyJ + safeNum(safeCall(t, "getMaxEnergy"), 0)
                if idx == 1 then
                    out.turbine.dumpMode = safeCall(t, "getDumpingMode") or "IDLE"
                end
            end
        end
        out.turbine.formed = anyTurbineFormed
        if out.turbine.steamCap > 0 then
            out.turbine.steamPct = out.turbine.steamAmount / out.turbine.steamCap
        end
        if out.turbine.maxEnergyJ > 0 then
            out.turbine.energyPct = out.turbine.energyJ / out.turbine.maxEnergyJ
        end

        -- 3. Induction Matrix
        if self.matrix and self.matrix.p then
            local m = self.matrix.p
            local formed, ok = safeCall(m, "isFormed")
            if ok then
                out.matrix.formed = formed == true
                out.matrix.energyJ = safeNum(safeCall(m, "getEnergy"), 0)
                out.matrix.maxEnergyJ = safeNum(safeCall(m, "getMaxEnergy"), 0)
                out.matrix.filledPct = safeNum(safeCall(m, "getEnergyFilledPercentage"), 0)
                out.matrix.lastInputJ = safeNum(safeCall(m, "getLastInput"), 0)
                out.matrix.lastOutputJ = safeNum(safeCall(m, "getLastOutput"), 0)
                out.matrix.netJ = out.matrix.lastInputJ - out.matrix.lastOutputJ
                out.matrix.transferCapJ = safeNum(safeCall(m, "getTransferCap"), 0)
            else
                out.matrix.connected = false
            end
        end

        return out
    end

    function self:readFuel()
        local out = {
            deuteriumAmount = 0,
            deuteriumCap = 0,
            deuteriumPct = nil,
            deuteriumTanks = 0,
            tritiumAmount = 0,
            tritiumCap = 0,
            tritiumPct = nil,
            tritiumTanks = 0,
            dtFuelAmount = 0,
            dtFuelCap = 0,
            dtFuelPct = nil,
            dtTanks = 0,
            separators = {
                count = #self.separators,
                active = 0,
                heavyWaterAmount = 0,
                energyUsageJ = 0,
            },
            snas = {
                count = #self.snas,
                sunlit = 0,
                productionRate = 0,
                peakProductionRate = 0,
                lithiumAmount = 0,
            },
        }

        -- 1. Chemical Tanks (grouped by stored chemical name)
        for _, entry in ipairs(self.chemTanks) do
            local stored, ok = safeCall(entry.p, "getStored")
            if ok then
                local amt, chemName = chemInfo(stored)
                local cap = safeNum(safeCall(entry.p, "getCapacity"), 0)
                local lname = chemName:lower()
                if lname:find("deuterium", 1, true) then
                    out.deuteriumAmount = out.deuteriumAmount + amt
                    out.deuteriumCap = out.deuteriumCap + cap
                    out.deuteriumTanks = out.deuteriumTanks + 1
                elseif lname:find("tritium", 1, true) then
                    out.tritiumAmount = out.tritiumAmount + amt
                    out.tritiumCap = out.tritiumCap + cap
                    out.tritiumTanks = out.tritiumTanks + 1
                elseif lname:find("fusion_fuel", 1, true) or lname:find("dt", 1, true) then
                    out.dtFuelAmount = out.dtFuelAmount + amt
                    out.dtFuelCap = out.dtFuelCap + cap
                    out.dtTanks = out.dtTanks + 1
                end
            end
        end
        if out.deuteriumCap > 0 then
            out.deuteriumPct = out.deuteriumAmount / out.deuteriumCap
        end
        if out.tritiumCap > 0 then
            out.tritiumPct = out.tritiumAmount / out.tritiumCap
        end
        if out.dtFuelCap > 0 then
            out.dtFuelPct = out.dtFuelAmount / out.dtFuelCap
        end

        -- 2. Electrolytic Separators (Deuterium production)
        for _, entry in ipairs(self.separators) do
            local inp, ok = safeCall(entry.p, "getInput")
            if ok then
                local hwAmt = chemInfo(inp)
                local usage = safeNum(safeCall(entry.p, "getEnergyUsage"), 0)
                local energy = safeNum(safeCall(entry.p, "getEnergy"), 0)
                out.separators.heavyWaterAmount = out.separators.heavyWaterAmount + hwAmt
                out.separators.energyUsageJ = out.separators.energyUsageJ + usage
                if hwAmt > 0 and energy > 0 then
                    out.separators.active = out.separators.active + 1
                end
            end
        end

        -- 3. Solar Neutron Activators (Tritium production)
        for _, entry in ipairs(self.snas) do
            local prod, ok = safeCall(entry.p, "getProductionRate")
            if ok then
                out.snas.productionRate = out.snas.productionRate + safeNum(prod, 0)
                out.snas.peakProductionRate = out.snas.peakProductionRate + safeNum(safeCall(entry.p, "getPeakProductionRate"), 0)
                if safeCall(entry.p, "canSeeSun") == true then
                    out.snas.sunlit = out.snas.sunlit + 1
                end
                local liAmt = chemInfo(safeCall(entry.p, "getInput"))
                out.snas.lithiumAmount = out.snas.lithiumAmount + liAmt
            end
        end

        return out
    end

    function self:setTurbineDumpMode(mode, turbineName)
        if #self.turbines == 0 then
            return false, "No turbines connected"
        end
        local updated = 0
        for _, entry in ipairs(self.turbines) do
            if (not turbineName) or entry.name == turbineName then
                local _, ok = safeCall(entry.p, "setDumpingMode", mode)
                if ok then updated = updated + 1 end
            end
        end
        if updated == 0 then
            return false, "Failed to update turbine dump mode"
        end
        return true, string.format("Set %d turbine(s) to %s", updated, tostring(mode))
    end

    return self
end

return M
