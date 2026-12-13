-- common/fmt.lua
-- Pure Lua 5.2 unit conversion and compact SCADA display formatters
-- for Mekanism (Joules <-> FE, mB/B, Kelvin, percentages, durations/ETAs).

local M = {}

M.DEFAULT_JOULES_PER_FE = 2.5
M.TICKS_PER_SECOND = 20

local FE_UNITS = { "FE", "kFE", "MFE", "GFE", "TFE", "PFE" }
local JOULE_UNITS = { "J", "kJ", "MJ", "GJ", "TJ", "PJ" }
local FLUID_UNITS = { "mB", "B", "kB", "MB", "GB" }
local TEMP_UNITS = { "K", "kK", "MK", "GK" }

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

function M.joulesToFE(joules, joulesPerFE)
    if not isFinite(joules) then return 0 end
    local ratio = (isFinite(joulesPerFE) and joulesPerFE > 0) and joulesPerFE or M.DEFAULT_JOULES_PER_FE
    return joules / ratio
end

function M.feToJoules(fe, joulesPerFE)
    if not isFinite(fe) then return 0 end
    local ratio = (isFinite(joulesPerFE) and joulesPerFE > 0) and joulesPerFE or M.DEFAULT_JOULES_PER_FE
    return fe * ratio
end

local function formatNumber(absVal, idx, decimals)
    if decimals ~= nil then
        return string.format("%." .. tostring(decimals) .. "f", absVal)
    end
    if idx == 1 then
        if absVal == math.floor(absVal) or absVal >= 100 then
            return string.format("%.0f", absVal)
        end
        return string.format("%.1f", absVal)
    end
    if absVal >= 100 then
        return string.format("%.1f", absVal)
    elseif absVal >= 10 then
        return string.format("%.1f", absVal)
    else
        return string.format("%.2f", absVal)
    end
end

function M.scale(val, units, opts)
    opts = opts or {}
    if not isFinite(val) then
        return "--"
    end

    local sign = ""
    if val < 0 then
        sign = "-"
    elseif opts.signed and val > 0 then
        sign = "+"
    end

    local absVal = math.abs(val)
    local idx = 1
    while absVal >= 1000 and idx < #units do
        absVal = absVal / 1000
        idx = idx + 1
    end

    local numStr = formatNumber(absVal, idx, opts.decimals)
    local sep = (opts.compact == true) and "" or " "
    local suffix = opts.suffix or ""
    return sign .. numStr .. sep .. units[idx] .. suffix
end

--- Format a value already in FE (e.g. 400000000 -> "400.0 MFE").
function M.fe(feVal, opts)
    return M.scale(feVal, FE_UNITS, opts)
end

--- Format an FE/t rate (supports opts.signed = true for net +/- deltas).
function M.feRate(fePerTick, opts)
    local o = {}
    if opts then
        for k, v in pairs(opts) do o[k] = v end
    end
    o.suffix = "/t"
    return M.scale(fePerTick, FE_UNITS, o)
end

--- Convert Mekanism Joules to FE and format cleanly.
function M.joulesAsFE(joules, opts)
    if not isFinite(joules) then return "--" end
    local ratio = opts and opts.joulesPerFE or M.DEFAULT_JOULES_PER_FE
    return M.fe(M.joulesToFE(joules, ratio), opts)
end

--- Convert Mekanism J/t to FE/t and format cleanly.
function M.joulesRateAsFE(joulesPerTick, opts)
    if not isFinite(joulesPerTick) then return "--" end
    local ratio = opts and opts.joulesPerFE or M.DEFAULT_JOULES_PER_FE
    return M.feRate(M.joulesToFE(joulesPerTick, ratio), opts)
end

--- Format raw Joules (e.g. 1000000000 -> "1.00 GJ").
function M.joules(val, opts)
    return M.scale(val, JOULE_UNITS, opts)
end

--- Format fluid or chemical volume in mB (e.g. 12500 -> "12.5 B").
function M.mb(val, opts)
    return M.scale(val, FLUID_UNITS, opts)
end

--- Format fluid or chemical flow rate in mB/t.
function M.mbRate(val, opts)
    local o = {}
    if opts then
        for k, v in pairs(opts) do o[k] = v end
    end
    o.suffix = "/t"
    return M.scale(val, FLUID_UNITS, o)
end

--- Format Kelvin temperature (e.g. 100000000 -> "100.0 MK").
function M.temp(kelvin, opts)
    return M.scale(kelvin, TEMP_UNITS, opts)
end

--- Format a 0..1 ratio as a clamped percentage string (e.g. 0.854 -> "85.4%").
function M.pct(ratio, decimals)
    if not isFinite(ratio) then return "--" end
    local clamped = math.max(0, math.min(1, ratio)) * 100
    local dec = decimals ~= nil and decimals or 1
    return string.format("%." .. tostring(dec) .. "f%%", clamped)
end

--- Format seconds into compact duration ("45s", "3m 5s", "1h 30m", ">99h", "--").
function M.duration(seconds)
    if not isFinite(seconds) or seconds < 0 then
        return "--"
    end
    local total = math.floor(seconds + 0.5)
    if total >= 360000 then
        return ">99h"
    elseif total >= 3600 then
        local h = math.floor(total / 3600)
        local m = math.floor((total % 3600) / 60)
        return string.format("%dh %dm", h, m)
    elseif total >= 60 then
        local m = math.floor(total / 60)
        local s = total % 60
        return string.format("%dm %ds", m, s)
    else
        return string.format("%ds", total)
    end
end

--- Compute ETA in seconds to reach target from current at ratePerTick (20 ticks/sec).
--- Returns nil if rate is 0 or moving away from target.
function M.etaSeconds(current, target, ratePerTick)
    if not isFinite(current) or not isFinite(target) or not isFinite(ratePerTick) then
        return nil
    end
    local delta = target - current
    if delta == 0 then
        return 0
    end
    if ratePerTick == 0 then
        return nil
    end
    -- Must be moving toward target
    if (delta > 0 and ratePerTick < 0) or (delta < 0 and ratePerTick > 0) then
        return nil
    end
    return math.abs(delta) / (math.abs(ratePerTick) * M.TICKS_PER_SECOND)
end

return M

