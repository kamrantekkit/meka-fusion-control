-- common/protocol.lua
-- Versioned Rednet protocol for meka-fusion-control (CC: Tweaked MC 1.21).
-- Shared by field PLC/RTU nodes (controller/) and Control Center HMIs (monitor/).

local M = {}

M.PROTOCOL = "mek_fusion_v1"
M.VERSION = 1

-- Default Mekanism fusion ignition requirement on final Laser Amplifier: 400 MFE = 1 GJ
M.LASER_READY_FE = 400000000
M.LASER_READY_JOULES = 1000000000
M.MIN_INJECTION_RATE = 0
M.MAX_INJECTION_RATE = 98

M.MSG = {
    TELEMETRY = "TELEMETRY",
    ALERT = "ALERT",
    CMD = "CMD",
    CMD_ACK = "CMD_ACK",
    PING = "PING",
    PONG = "PONG",
}

M.SUBSYSTEM = {
    REACTOR = "reactor",
    LASER = "laser",
    LASER_CUBES = "laser_cubes",
    POWER = "power",
    FUEL = "fuel",
}

M.SEVERITY = {
    OK = "OK",
    WARN = "WARN",
    CRITICAL = "CRITICAL",
}

M.MODE = {
    MANUAL = "MANUAL",
    AUTO = "AUTO",
}

M.IGNITE_STATE = {
    IDLE = "IDLE",
    CHECKING = "CHECKING",
    FIRING = "FIRING",
    VERIFYING = "VERIFYING",
    FAILED = "FAILED",
    IGNITED = "IGNITED",
}

M.DUMP_MODE = {
    IDLE = "IDLE",
    DUMPING_EXCESS = "DUMPING_EXCESS",
    DUMPING = "DUMPING",
}

M.CMD = {
    PREP_LASER = "PREP_LASER",
    FIRE_LASER = "FIRE_LASER",
    IGNITE = "IGNITE",
    SHUTDOWN = "SHUTDOWN",
    SET_INJECTION_RATE = "SET_INJECTION_RATE",
    SET_MODE = "SET_MODE",
    SET_AUTO_THRESHOLDS = "SET_AUTO_THRESHOLDS",
    SET_TURBINE_DUMP_MODE = "SET_TURBINE_DUMP_MODE",
    EMERGENCY_STOP = "EMERGENCY_STOP",
    REQUEST_STATUS = "REQUEST_STATUS",
}

M.ALARM = {
    LOW_DEUTERIUM = "LOW_DEUTERIUM",
    LOW_TRITIUM = "LOW_TRITIUM",
    NO_HOHLRAUM = "NO_HOHLRAUM",
    LASER_CHARGING = "LASER_CHARGING",
    LASER_PREPPING = "LASER_PREPPING",
    BOILER_WATER_LOW = "BOILER_WATER_LOW",
    BOILER_STEAM_FULL = "BOILER_STEAM_FULL",
    TURBINE_MAX = "TURBINE_MAX",
    BATTERY_FULL = "BATTERY_FULL",
    REACTOR_UNFORMED = "REACTOR_UNFORMED",
    NODE_OFFLINE = "NODE_OFFLINE",
    ESTOP_ACTIVE = "ESTOP_ACTIVE",
}

local VALID_MSG = {}
for _, v in pairs(M.MSG) do VALID_MSG[v] = true end

local VALID_SUBSYSTEM = {}
for _, v in pairs(M.SUBSYSTEM) do VALID_SUBSYSTEM[v] = true end

local VALID_CMD = {}
for _, v in pairs(M.CMD) do VALID_CMD[v] = true end

local VALID_MODE = {}
for _, v in pairs(M.MODE) do VALID_MODE[v] = true end

local VALID_DUMP_MODE = {}
for _, v in pairs(M.DUMP_MODE) do VALID_DUMP_MODE[v] = true end

local function nowMs()
    if os and os.epoch then
        return os.epoch("utc")
    end
    return 0
end

local function localId()
    if os and os.getComputerID then
        return os.getComputerID()
    end
    return -1
end

local function basePacket(msgType, payload, opts)
    opts = opts or {}
    return {
        v = M.VERSION,
        type = msgType,
        ts = opts.ts or nowMs(),
        seq = opts.seq or 0,
        senderId = opts.senderId or localId(),
        data = payload or {},
    }
end

--- Clamp an injection rate to Mekanism's valid even range [0, 98].
function M.clampInjectionRate(rate)
    local n = tonumber(rate)
    if not n or n ~= n then return 0 end
    if n <= M.MIN_INJECTION_RATE then return M.MIN_INJECTION_RATE end
    if n >= M.MAX_INJECTION_RATE then return M.MAX_INJECTION_RATE end
    local rounded = math.floor(n + 0.5)
    -- Mekanism fusion injection rate must be even (0, 2, 4, ..., 98)
    if rounded % 2 ~= 0 then
        rounded = rounded - 1
    end
    return math.max(M.MIN_INJECTION_RATE, math.min(M.MAX_INJECTION_RATE, rounded))
end

--- Create a subsystem telemetry packet ("reactor" | "power" | "fuel").
function M.makeTelemetry(nodeId, subsystem, metrics, opts)
    local sub = subsystem or M.SUBSYSTEM.REACTOR
    return basePacket(M.MSG.TELEMETRY, {
        nodeId = nodeId or ("node_" .. tostring(localId())),
        subsystem = sub,
        groupId = sub,
        metrics = metrics or {},
    }, opts)
end

function M.makeAlert(nodeId, severity, title, message, meta, opts)
    return basePacket(M.MSG.ALERT, {
        nodeId = nodeId or ("node_" .. tostring(localId())),
        severity = severity or M.SEVERITY.WARN,
        title = title or "ALERT",
        message = message or "",
        meta = meta or {},
    }, opts)
end

function M.makeCmd(cmd, args, targetId, opts)
    opts = opts or {}
    return basePacket(M.MSG.CMD, {
        cmd = cmd,
        args = args or {},
        targetId = targetId,
        subsystem = opts.subsystem,
        groupId = opts.groupId or opts.subsystem,
    }, opts)
end

function M.makeCmdAck(cmdSeq, ok, message, meta, opts)
    return basePacket(M.MSG.CMD_ACK, {
        replyTo = cmdSeq,
        ok = ok == true,
        message = message or "",
        meta = meta or {},
    }, opts)
end

function M.makePing(opts)
    return basePacket(M.MSG.PING, {}, opts)
end

function M.makePong(pingSeq, opts)
    return basePacket(M.MSG.PONG, { replyTo = pingSeq }, opts)
end

function M.validate(pkt, expectedType)
    if type(pkt) ~= "table" then
        return false, "packet is not a table"
    end
    if pkt.v ~= M.VERSION then
        return false, "version mismatch: " .. tostring(pkt.v)
    end
    if type(pkt.type) ~= "string" or not VALID_MSG[pkt.type] then
        return false, "invalid packet type: " .. tostring(pkt.type)
    end
    if expectedType and pkt.type ~= expectedType then
        return false, "unexpected type: " .. pkt.type
    end
    if type(pkt.data) ~= "table" then
        return false, "missing data table"
    end
    return true, nil
end

function M.validateTelemetry(pkt)
    local ok, err = M.validate(pkt, M.MSG.TELEMETRY)
    if not ok then return false, err end
    local d = pkt.data
    if type(d.nodeId) ~= "string" or d.nodeId == "" then
        return false, "missing telemetry nodeId"
    end
    local sub = d.subsystem or d.groupId
    if not VALID_SUBSYSTEM[sub] then
        return false, "invalid telemetry subsystem: " .. tostring(sub)
    end
    if type(d.metrics) ~= "table" then
        return false, "missing telemetry metrics table"
    end
    return true, nil
end

function M.validateCmd(pkt)
    local ok, err = M.validate(pkt, M.MSG.CMD)
    if not ok then return false, err end
    local d = pkt.data
    if type(d.cmd) ~= "string" or not VALID_CMD[d.cmd] then
        return false, "unknown command: " .. tostring(d.cmd)
    end
    if type(d.args) ~= "table" then
        return false, "missing command args table"
    end
    if d.cmd == M.CMD.SET_INJECTION_RATE then
        if type(d.args.rate) ~= "number" then
            return false, "SET_INJECTION_RATE requires numeric args.rate"
        end
    elseif d.cmd == M.CMD.SET_MODE then
        if not VALID_MODE[d.args.mode] then
            return false, "SET_MODE requires valid args.mode (MANUAL|AUTO)"
        end
    elseif d.cmd == M.CMD.SET_TURBINE_DUMP_MODE then
        if not VALID_DUMP_MODE[d.args.mode] then
            return false, "SET_TURBINE_DUMP_MODE requires valid args.mode"
        end
    end
    return true, nil
end

return M
