-- tools/probe.lua
-- Generic Stage 0 Hardware & Peripheral Discovery Probe for CC: Tweaked (MC 1.21).
-- Scans all attached peripherals (local sides + wired modem network), lists their
-- types & methods, and safely samples common read-only telemetry methods (Mekanism,
-- Create, Advanced Peripherals, and standard CC inventories).

local OUTPUT_FILE = "probe_dump.json"

local SAFE_PROBES = {
    -- Generic / Mekanism Multiblocks & Fusion Reactor
    { method = "isFormed", args = {} },
    { method = "getStatus", args = {} },
    { method = "isIgnited", args = {} },
    { method = "getPlasmaTemperature", args = {} },
    { method = "getCaseTemperature", args = {} },
    { method = "getTemperature", args = {} },
    { method = "getInjectionRate", args = {} },
    { method = "getMinInjectionRate", args = { true } },
    { method = "getIgnitionTemperature", args = { true } },
    { method = "getPassiveGeneration", args = { true } },
    { method = "getProductionRate", args = {} },
    { method = "getSteamProduction", args = {} },
    { method = "getHohlraum", args = {} },
    { method = "getDeuterium", args = {} },
    { method = "getDeuteriumCapacity", args = {} },
    { method = "getTritium", args = {} },
    { method = "getTritiumCapacity", args = {} },
    { method = "getDTFuel", args = {} },
    { method = "getDTFuelCapacity", args = {} },
    { method = "getWater", args = {} },
    { method = "getWaterCapacity", args = {} },
    { method = "getSteam", args = {} },
    { method = "getSteamCapacity", args = {} },
    -- Boiler, Turbine & Induction Matrix
    { method = "getBoilRate", args = {} },
    { method = "getMaxBoilRate", args = {} },
    { method = "getBoilCapacity", args = {} },
    { method = "getWaterFilledPercentage", args = {} },
    { method = "getSteamFilledPercentage", args = {} },
    { method = "getFlowRate", args = {} },
    { method = "getMaxFlowRate", args = {} },
    { method = "getDumpingMode", args = {} },
    { method = "getMaxProduction", args = {} },
    { method = "getEnergy", args = {} },
    { method = "getMaxEnergy", args = {} },
    { method = "getEnergyFilledPercentage", args = {} },
    { method = "getLastInput", args = {} },
    { method = "getLastOutput", args = {} },
    { method = "getTransferCap", args = {} },
    -- Laser Amplifier, Chemical Tanks & Fuel Machines
    { method = "getMinThreshold", args = {} },
    { method = "getMaxThreshold", args = {} },
    { method = "getRedstoneMode", args = {} },
    { method = "getStored", args = {} },
    { method = "getCapacity", args = {} },
    { method = "getFilledPercentage", args = {} },
    { method = "getInput", args = {} },
    { method = "getLeftOutput", args = {} },
    { method = "getRightOutput", args = {} },
    { method = "getFluid", args = {} },
    -- Advanced Peripherals & CC Inventories
    { method = "getBlockData", args = {} },
    { method = "getOnlinePlayers", args = {} },
    { method = "size", args = {} },
    { method = "list", args = {} },
}

local function hasMethod(methods, target)
    for _, m in ipairs(methods) do
        if m == target then return true end
    end
    return false
end

local function safeSerialize(val)
    local ok, json = pcall(textutils.serialiseJSON, val)
    if ok then return json end
    return textutils.serialise(val)
end

local function main()
    local names = peripheral.getNames()
    table.sort(names)

    local report = {
        computerId = os.getComputerID(),
        computerLabel = os.getComputerLabel(),
        timestampUtc = os.epoch("utc"),
        peripherals = {},
    }

    print("=== Stage 0 Peripheral Probe ===")
    print(string.format("Computer #%d (%s) | Found %d peripheral(s)\n",
        report.computerId, tostring(report.computerLabel or "unlabeled"), #names))

    for _, name in ipairs(names) do
        local types = { peripheral.getType(name) }
        local methods = peripheral.getMethods(name) or {}
        table.sort(methods)

        local p = peripheral.wrap(name)
        local samples = {}

        if p then
            for _, probe in ipairs(SAFE_PROBES) do
                if hasMethod(methods, probe.method) and type(p[probe.method]) == "function" then
                    local ok, res1, res2 = pcall(p[probe.method], table.unpack(probe.args))
                    if ok then
                        samples[probe.method] = (res2 ~= nil) and { res1, res2 } or res1
                    else
                        samples[probe.method] = { error = tostring(res1) }
                    end
                end
            end
        end

        report.peripherals[name] = {
            types = types,
            methods = methods,
            samples = samples,
        }

        print(string.format("[%s] types=%s (%d methods)",
            name, table.concat(types, ", "), #methods))
    end

    local f = fs.open(OUTPUT_FILE, "w")
    if f then
        f.write(safeSerialize(report))
        f.close()
        print("\nSaved full dump to: " .. OUTPUT_FILE)
        print("Record verified APIs in docs/mods/ before coding Stage 2!")
    else
        printError("Failed to write " .. OUTPUT_FILE)
    end
end

main()
