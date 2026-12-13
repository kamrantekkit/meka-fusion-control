-- controller/laser_cubes_hw.lua
-- pcall-guarded hardware wrapper for the dedicated laser_cubes_plc computer.
-- Controls the Energy Cubes (*EnergyCube) feeding the 9 Laser Emitters.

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

local function isEnergyCube(P, name)
    for _, t in ipairs(getTypes(P, name)) do
        if type(t) == "string" and t:lower():match("energycube$") then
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
        relayName = nil,
        relay = nil,
        cubes = {},
        cubesEnabled = false,
    }

    function self:discover()
        self.relayName = nil
        self.relay = nil
        self.cubes = {}

        local names = P.getNames()
        table.sort(names)

        for _, name in ipairs(names) do
            if not self.relay and ((P.hasType and P.hasType(name, "redstone_relay")) or (P.getType and P.getType(name) == "redstone_relay")) then
                self.relayName = name
                self.relay = P.wrap(name)
            elseif isEnergyCube(P, name) then
                table.insert(self.cubes, { name = name, p = P.wrap(name) })
            end
        end

        return {
            relay = self.relayName,
            cubes = #self.cubes,
        }
    end

    --- Enable or disable Energy Cubes feeding the 9 laser emitters.
    --- Mekanism: "DISABLED" = ignore redstone (output ON), "HIGH" = require signal (output OFF).
    function self:setPrepEnabled(enabled)
        enabled = enabled == true
        self.cubesEnabled = enabled

        if self.cfg.prepViaRelay and self.relay and self.cfg.prepRelaySide then
            safeCall(self.relay, "setOutput", self.cfg.prepRelaySide, enabled)
            return true
        end

        local mode = enabled and "DISABLED" or "HIGH"
        for _, entry in ipairs(self.cubes) do
            safeCall(entry.p, "setRedstoneMode", mode)
        end
        return true
    end

    function self:initSafety()
        self:setPrepEnabled(false)
    end

    function self:read()
        if #self.cubes == 0 and not (self.cfg.prepViaRelay and self.relay) then
            self:discover()
        end

        local out = {
            connected = (#self.cubes > 0) or (self.cfg.prepViaRelay == true and self.relay ~= nil),
            energyCubesCount = #self.cubes,
            cubesEnabled = self.cubesEnabled,
            cubesEnergyJ = 0,
            cubesMaxEnergyJ = 0,
            cubesPct = 0,
        }

        for _, entry in ipairs(self.cubes) do
            local ce, ok = safeCall(entry.p, "getEnergy")
            if ok then
                out.cubesEnergyJ = out.cubesEnergyJ + safeNum(ce, 0)
                out.cubesMaxEnergyJ = out.cubesMaxEnergyJ + safeNum(safeCall(entry.p, "getMaxEnergy"), 0)
            end
        end
        if out.cubesMaxEnergyJ > 0 then
            out.cubesPct = out.cubesEnergyJ / out.cubesMaxEnergyJ
        end

        return out
    end

    function self:applySafeState()
        self:setPrepEnabled(false)
    end

    return self
end

return M
