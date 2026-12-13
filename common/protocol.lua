-- common/protocol.lua
-- Generic versioned rednet protocol skeleton for CC: Tweaked (MC 1.21) projects.
-- Customize M.PROTOCOL (e.g. "mek_fusion_v1") and add project-specific MSG/CMD constants.

local M = {}

M.PROTOCOL = "cc_app_v1"
M.VERSION = 1

M.MSG = {
    TELEMETRY = "TELEMETRY",
    ALERT = "ALERT",
    CMD = "CMD",
    PING = "PING",
    PONG = "PONG",
}

M.SEVERITY = {
    OK = "OK",
    WARN = "WARN",
    CRITICAL = "CRITICAL",
}

M.CMD = {
    SET_ENABLED = "SET_ENABLED",
    SET_PARAM = "SET_PARAM",
    EMERGENCY_STOP = "EMERGENCY_STOP",
    REQUEST_STATUS = "REQUEST_STATUS",
}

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

function M.makeTelemetry(nodeId, groupId, metrics, opts)
    return basePacket(M.MSG.TELEMETRY, {
        nodeId = nodeId or ("node_" .. tostring(localId())),
        groupId = groupId or "default",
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
        groupId = opts.groupId,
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
    if type(pkt.type) ~= "string" then
        return false, "missing packet type"
    end
    if expectedType and pkt.type ~= expectedType then
        return false, "unexpected type: " .. pkt.type
    end
    if type(pkt.data) ~= "table" then
        return false, "missing data table"
    end
    return true, nil
end

return M
