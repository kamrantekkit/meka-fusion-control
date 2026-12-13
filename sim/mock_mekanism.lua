-- sim/mock_mekanism.lua
-- Realistic Mekanism 1.21 mock peripherals matching verified tools/probe_dump.json APIs.
-- Used by CraftOS-PC unit and integration tests in sim/run_sim.lua.

local M = {}

function M.newFusionReactor(opts)
    opts = opts or {}
    local s = {
        formed = opts.formed ~= false,
        ignited = opts.ignited == true,
        plasmaTemp = opts.plasmaTemp or 329.18,
        caseTemp = opts.caseTemp or 329.18,
        ignitionTemp = opts.ignitionTemp or 100000001.33,
        injectionRate = opts.injectionRate or 2,
        minInjectionRate = opts.minInjectionRate or 2,
        productionRate = opts.productionRate or 0,
        passiveGen = opts.passiveGen or 250000,
        hohlraum = opts.hohlraum or { name = "mekanismgenerators:hohlraum", count = 1 },
        deuterium = opts.deuterium or { name = "mekanismgenerators:deuterium", amount = 1000 },
        tritium = opts.tritium or { name = "mekanismgenerators:tritium", amount = 1000 },
        dtFuel = opts.dtFuel or { name = "mekanism:empty", amount = 0 },
        waterCapacity = opts.waterCapacity or 0,
        steamCapacity = opts.steamCapacity or 0,
    }

    return {
        _state = s,
        isFormed = function() return s.formed end,
        isIgnited = function() return s.ignited end,
        getPlasmaTemperature = function() return s.plasmaTemp end,
        getCaseTemperature = function() return s.caseTemp end,
        getIgnitionTemperature = function() return s.ignitionTemp end,
        getInjectionRate = function() return s.injectionRate end,
        setInjectionRate = function(rate)
            s.injectionRate = rate
            if rate == 0 then
                s.ignited = false
                s.productionRate = 0
            end
        end,
        getMinInjectionRate = function() return s.minInjectionRate end,
        getProductionRate = function() return s.productionRate end,
        getPassiveGeneration = function() return s.passiveGen end,
        getHohlraum = function() return s.hohlraum end,
        getDeuterium = function() return s.deuterium end,
        getDeuteriumCapacity = function() return 1000 end,
        getTritium = function() return s.tritium end,
        getTritiumCapacity = function() return 1000 end,
        getDTFuel = function() return s.dtFuel end,
        getDTFuelCapacity = function() return 1000 end,
        getWater = function() return { name = "minecraft:empty", amount = 0 } end,
        getWaterCapacity = function() return s.waterCapacity end,
        getWaterFilledPercentage = function()
            if s.waterCapacity == 0 then return 0 / 0 end
            return 0
        end,
        getSteam = function() return { name = "mekanism:empty", amount = 0 } end,
        getSteamCapacity = function() return s.steamCapacity end,
        getSteamFilledPercentage = function()
            if s.steamCapacity == 0 then return 0 / 0 end
            return 0
        end,
        isActiveCooledLogic = function() return s.waterCapacity > 0 end,
    }
end

function M.newLaserAmplifier(opts)
    opts = opts or {}
    local s = {
        energy = opts.energy or 1000000000, -- 1 GJ = 400 MFE
        maxEnergy = opts.maxEnergy or 5000000000,
        minThreshold = opts.minThreshold or 1000000000,
        maxThreshold = opts.maxThreshold or 5000000000,
        redstoneMode = opts.redstoneMode or "HIGH",
        firedCount = 0,
        onFire = opts.onFire,
    }

    return {
        _state = s,
        getEnergy = function() return s.energy end,
        getMaxEnergy = function() return s.maxEnergy end,
        getEnergyFilledPercentage = function() return s.energy / s.maxEnergy end,
        getMinThreshold = function() return s.minThreshold end,
        setMinThreshold = function(v) s.minThreshold = v end,
        getMaxThreshold = function() return s.maxThreshold end,
        setMaxThreshold = function(v) s.maxThreshold = v end,
        getRedstoneMode = function() return s.redstoneMode end,
        setRedstoneMode = function(mode)
            s.redstoneMode = mode
            if mode == "DISABLED" and s.energy >= s.minThreshold then
                s.firedCount = s.firedCount + 1
                s.energy = 0
                if s.onFire then s.onFire() end
            end
        end,
    }
end

function M.newBoiler(opts)
    opts = opts or {}
    local s = {
        formed = opts.formed ~= false,
        temp = opts.temp or 450.5,
        boilRate = opts.boilRate or 120000,
        maxBoilRate = opts.maxBoilRate or 120000,
        boilCapacity = opts.boilCapacity or 81920000,
        waterAmount = opts.waterAmount or 70000000,
        waterCap = opts.waterCap or 73664000,
        steamAmount = opts.steamAmount or 5000000,
        steamCap = opts.steamCap or 103680000,
    }

    return {
        _state = s,
        isFormed = function() return s.formed end,
        getTemperature = function() return s.temp end,
        getBoilRate = function() return s.boilRate end,
        getMaxBoilRate = function() return s.maxBoilRate end,
        getBoilCapacity = function() return s.boilCapacity end,
        getWater = function() return { name = "minecraft:water", amount = s.waterAmount } end,
        getWaterCapacity = function() return s.waterCap end,
        getWaterFilledPercentage = function() return s.waterAmount / s.waterCap end,
        getSteam = function() return { name = "mekanism:steam", amount = s.steamAmount } end,
        getSteamCapacity = function() return s.steamCap end,
        getSteamFilledPercentage = function() return s.steamAmount / s.steamCap end,
    }
end

function M.newTurbine(opts)
    opts = opts or {}
    local s = {
        formed = opts.formed ~= false,
        productionRate = opts.productionRate or 50000000, -- 20 MFE/t
        maxProduction = opts.maxProduction or 110400000,
        flowRate = opts.flowRate or 120000,
        maxFlowRate = opts.maxFlowRate or 11040000,
        steamAmount = opts.steamAmount or 1000000,
        steamCap = opts.steamCap or 258944000,
        energy = opts.energy or 1000000,
        maxEnergy = opts.maxEnergy or 83232000000,
        dumpMode = opts.dumpMode or "IDLE",
    }

    return {
        _state = s,
        isFormed = function() return s.formed end,
        getProductionRate = function() return s.productionRate end,
        getMaxProduction = function() return s.maxProduction end,
        getFlowRate = function() return s.flowRate end,
        getMaxFlowRate = function() return s.maxFlowRate end,
        getLastSteamInputRate = function() return s.flowRate end,
        getSteam = function() return { name = "mekanism:steam", amount = s.steamAmount } end,
        getSteamCapacity = function() return s.steamCap end,
        getSteamFilledPercentage = function() return s.steamAmount / s.steamCap end,
        getEnergy = function() return s.energy end,
        getMaxEnergy = function() return s.maxEnergy end,
        getEnergyFilledPercentage = function() return s.energy / s.maxEnergy end,
        getDumpingMode = function() return s.dumpMode end,
        setDumpingMode = function(mode) s.dumpMode = mode end,
    }
end

function M.newInductionMatrix(opts)
    opts = opts or {}
    local s = {
        formed = opts.formed ~= false,
        energy = opts.energy or 7.68e15,
        maxEnergy = opts.maxEnergy or 1.536e16,
        lastInput = opts.lastInput or 50000000,
        lastOutput = opts.lastOutput or 10000000,
        transferCap = opts.transferCap or 33554432000,
    }

    return {
        _state = s,
        isFormed = function() return s.formed end,
        getEnergy = function() return s.energy end,
        getMaxEnergy = function() return s.maxEnergy end,
        getEnergyFilledPercentage = function() return s.energy / s.maxEnergy end,
        getLastInput = function() return s.lastInput end,
        getLastOutput = function() return s.lastOutput end,
        getTransferCap = function() return s.transferCap end,
    }
end

function M.newChemicalTank(chemicalName, amount, capacity)
    local s = {
        name = chemicalName or "mekanism:empty",
        amount = amount or 0,
        capacity = capacity or 8192000,
        dumpMode = "IDLE",
    }

    return {
        _state = s,
        getStored = function() return { name = s.name, amount = s.amount } end,
        getCapacity = function() return s.capacity end,
        getFilledPercentage = function() return s.amount / s.capacity end,
        getDumpingMode = function() return s.dumpMode end,
    }
end

function M.newElectrolyticSeparator(opts)
    opts = opts or {}
    local s = {
        input = opts.input or { name = "mekanism:heavy_water", amount = 24000 },
        left = opts.left or { name = "mekanismgenerators:deuterium", amount = 2400 },
        right = opts.right or { name = "mekanism:oxygen", amount = 1200 },
        energy = opts.energy or 160000,
        maxEnergy = opts.maxEnergy or 160000,
        energyUsage = opts.energyUsage or 800,
    }

    return {
        _state = s,
        getInput = function() return s.input end,
        getLeftOutput = function() return s.left end,
        getRightOutput = function() return s.right end,
        getEnergy = function() return s.energy end,
        getMaxEnergy = function() return s.maxEnergy end,
        getEnergyFilledPercentage = function() return s.energy / s.maxEnergy end,
        getEnergyUsage = function() return s.energyUsage end,
    }
end

function M.newSolarNeutronActivator(opts)
    opts = opts or {}
    local s = {
        input = opts.input or { name = "mekanism:lithium", amount = 10000 },
        output = opts.output or { name = "mekanismgenerators:tritium", amount = 2000 },
        productionRate = opts.productionRate or 4,
        peakProductionRate = opts.peakProductionRate or 8,
        canSeeSun = opts.canSeeSun ~= false,
    }

    return {
        _state = s,
        getInput = function() return s.input end,
        getOutput = function() return s.output end,
        getProductionRate = function() return s.productionRate end,
        getPeakProductionRate = function() return s.peakProductionRate end,
        canSeeSun = function() return s.canSeeSun end,
    }
end

function M.newEnergyCube(opts)
    opts = opts or {}
    local s = {
        energy = opts.energy or 256000000,
        maxEnergy = opts.maxEnergy or 256000000,
        redstoneMode = opts.redstoneMode or "HIGH",
    }

    return {
        _state = s,
        getEnergy = function() return s.energy end,
        getMaxEnergy = function() return s.maxEnergy end,
        getEnergyFilledPercentage = function() return s.energy / s.maxEnergy end,
        getRedstoneMode = function() return s.redstoneMode end,
        setRedstoneMode = function(mode) s.redstoneMode = mode end,
    }
end

function M.newRedstoneRelay()
    local outputs = {}
    return {
        _outputs = outputs,
        getOutput = function(side) return outputs[side] == true end,
        setOutput = function(side, val) outputs[side] = val == true end,
        getInput = function() return false end,
    }
end

return M
