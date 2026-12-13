-- controller/laser_hw.lua
-- pcall-guarded hardware wrapper for the dedicated laser_plc computer.
-- Manages ONLY the final Laser Amplifier (400 MFE / 1 GJ ready threshold + fire pulse).
-- Energy Cubes feeding the 9 emitters are controlled separately by laser_cubes_plc.

local Protocol = require("common.protocol")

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

function M.new(cfg, periphApi)
    cfg = cfg or {}
    local P = periphApi or peripheral

    local self = {
        cfg = cfg,
        laserName = nil,
        laser = nil,
        relayName = nil,
        relay = nil,
        lastLaserMode = nil,
    }

    function self:discover()
        self.laserName = nil
        self.laser = nil
        self.relayName = nil
        self.relay = nil

        local names = P.getNames()
        table.sort(names)

        if self.cfg.laserPeripheral and self.cfg.laserPeripheral ~= "" then
            local w = P.wrap(self.cfg.laserPeripheral)
            if w then
                self.laserName = self.cfg.laserPeripheral
                self.laser = w
            end
        end

        for _, name in ipairs(names) do
            if not self.laser and ((P.hasType and P.hasType(name, "laserAmplifier")) or (P.getType and P.getType(name) == "laserAmplifier")) then
                self.laserName = name
                self.laser = P.wrap(name)
            elseif not self.relay and ((P.hasType and P.hasType(name, "redstone_relay")) or (P.getType and P.getType(name) == "redstone_relay")) then
                self.relayName = name
                self.relay = P.wrap(name)
            end
        end

        return {
            laser = self.laserName,
            relay = self.relayName,
        }
    end

    function self:initSafety()
        local thresh = self.cfg.laserReadyJoules or Protocol.LASER_READY_JOULES
        if self.laser then
            safeCall(self.laser, "setMinThreshold", thresh)
            safeCall(self.laser, "setRedstoneMode", "HIGH")
            self.lastLaserMode = "HIGH"
        end
    end

    --- Set final Laser Amplifier fire/hold state.
    function self:setLaserFiring(firing)
        firing = firing == true
        if self.cfg.fireViaRelay and self.relay and self.cfg.laserRelaySide then
            safeCall(self.relay, "setOutput", self.cfg.laserRelaySide, firing)
            return true
        end
        if self.laser then
            local mode = firing and "DISABLED" or "HIGH"
            if self.lastLaserMode ~= mode then
                safeCall(self.laser, "setRedstoneMode", mode)
                self.lastLaserMode = mode
            end
            return true
        end
        return false
    end

    function self:read()
        if not self.laser then
            self:discover()
        end

        local readyThresh = self.cfg.laserReadyJoules or Protocol.LASER_READY_JOULES
        local out = {
            connected = self.laser ~= nil,
            laserEnergyJ = 0,
            laserMaxEnergyJ = 5000000000,
            laserReadyJoules = readyThresh,
            laserPct = 0,          -- Percentage toward 400 MFE ignition target (0..1)
            laserBufferPct = 0,    -- Percentage of 5 GJ total amplifier buffer
            laserReady = false,
            laserRedstoneMode = "UNKNOWN",
        }

        if self.laser then
            local e, ok = safeCall(self.laser, "getEnergy")
            if ok then
                out.laserEnergyJ = safeNum(e, 0)
                out.laserMaxEnergyJ = safeNum(safeCall(self.laser, "getMaxEnergy"), 5000000000)
                out.laserReady = out.laserEnergyJ >= readyThresh
                out.laserPct = readyThresh > 0 and math.min(1, out.laserEnergyJ / readyThresh) or 0
                out.laserBufferPct = out.laserMaxEnergyJ > 0 and (out.laserEnergyJ / out.laserMaxEnergyJ) or 0
                out.laserRedstoneMode = safeCall(self.laser, "getRedstoneMode") or "UNKNOWN"
            else
                self.laser = nil
                out.connected = false
            end
        end

        return out
    end

    function self:applySafeState()
        self:setLaserFiring(false)
    end

    return self
end

return M
