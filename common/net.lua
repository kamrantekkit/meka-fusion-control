-- common/net.lua
-- Rednet wrapper with modem auto-discovery, sequence numbering, heartbeat watchdog,
-- and pure-Lua 5.2 keyed packet authentication + replay protection.

local Protocol = require("common.protocol")
local Config = require("common.config")

local M = {}

M.SECRET_PATH = ".net_secret.json"
M.MAX_PACKET_AGE_MS = 15000

local seqCounter = 0
local activeSecret = nil
local seenNonces = {}

local function nextSeq()
    seqCounter = seqCounter + 1
    return seqCounter
end

local function nowMs()
    if os and os.epoch then
        return os.epoch("utc")
    end
    return 0
end

local function canonicalize(val)
    local t = type(val)
    if t == "nil" then
        return "nil"
    elseif t == "boolean" or t == "number" then
        return tostring(val)
    elseif t == "string" then
        return string.format("%q", val)
    elseif t == "table" then
        local keys = {}
        for k in pairs(val) do
            table.insert(keys, k)
        end
        table.sort(keys, function(a, b)
            return tostring(a) < tostring(b)
        end)
        local parts = {}
        for _, k in ipairs(keys) do
            table.insert(parts, tostring(k) .. "=" .. canonicalize(val[k]))
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return tostring(val)
end

local function mix32(str, seedA, seedB)
    local h1 = seedA
    local h2 = seedB
    for i = 1, #str do
        local b = string.byte(str, i)
        h1 = bit32.bxor(h1, b)
        h1 = (h1 * 16777619) % 4294967296
        h1 = bit32.lrotate(h1, 7)

        h2 = bit32.bxor(h2, bit32.bxor(b, bit32.band(i, 255)))
        h2 = (h2 * 2246822519) % 4294967296
        h2 = bit32.rrotate(h2, 11)

        h1 = bit32.bxor(h1, bit32.rshift(h2, 13))
    end
    return string.format("%08x%08x", h1, h2)
end

function M.computeMac(secret, pkt)
    local payload = table.concat({
        tostring(pkt.v or ""),
        tostring(pkt.type or ""),
        tostring(pkt.seq or ""),
        tostring(pkt.ts or ""),
        tostring(pkt.senderId or ""),
        canonicalize(pkt.data),
    }, "|")
    local inner = mix32(secret .. "::inner::" .. payload, 0x811C9DC5, 0x9E3779B9)
    return mix32(secret .. "::outer::" .. inner, 0x243F6A88, 0x85A308D3)
end

function M.setSecret(secret)
    if type(secret) == "string" and secret ~= "" then
        activeSecret = secret
    else
        activeSecret = nil
    end
    seenNonces = {}
end

function M.getSecret()
    return activeSecret
end

function M.configureSecret(cfgKey, secretPath)
    if type(cfgKey) == "string" and cfgKey ~= "" then
        M.setSecret(cfgKey)
        return true, "config"
    end
    local path = secretPath or M.SECRET_PATH
    local data, existed = Config.load(path, { netKey = "" })
    if existed and type(data.netKey) == "string" and data.netKey ~= "" then
        M.setSecret(data.netKey)
        return true, "secret_file"
    end
    M.setSecret(nil)
    return false, "none"
end

function M.sign(pkt)
    if activeSecret then
        pkt.auth = M.computeMac(activeSecret, pkt)
    end
    return pkt
end

local function pruneNonces(currentMs)
    local cutoff = currentMs - (M.MAX_PACKET_AGE_MS * 2)
    for k, ts in pairs(seenNonces) do
        if ts < cutoff then
            seenNonces[k] = nil
        end
    end
end

function M.verify(pkt, currentMs)
    if not activeSecret then
        return true, nil
    end
    if type(pkt) ~= "table" or type(pkt.auth) ~= "string" then
        return false, "missing auth signature"
    end
    if pkt.auth ~= M.computeMac(activeSecret, pkt) then
        return false, "invalid auth signature"
    end
    local now = currentMs or nowMs()
    local pktTs = tonumber(pkt.ts) or 0
    if now > 0 and pktTs > 0 and math.abs(now - pktTs) > M.MAX_PACKET_AGE_MS then
        return false, "stale packet timestamp"
    end
    local nonceKey = tostring(pkt.senderId) .. ":" .. tostring(pktTs) .. ":" .. tostring(pkt.seq)
    if seenNonces[nonceKey] then
        return false, "replayed packet"
    end
    seenNonces[nonceKey] = now
    pruneNonces(now)
    return true, nil
end

function M.openAllModems()
    local opened = {}
    if not peripheral or not rednet then
        return opened
    end
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, "modem") then
            if not rednet.isOpen(name) then
                pcall(rednet.open, name)
            end
            if rednet.isOpen(name) then
                table.insert(opened, name)
            end
        end
    end
    return opened
end

function M.broadcast(pkt)
    if type(pkt) ~= "table" then
        return false, "packet must be a table"
    end
    pkt.seq = nextSeq()
    pkt.ts = pkt.ts or nowMs()
    M.sign(pkt)
    local ok, err = pcall(rednet.broadcast, pkt, Protocol.PROTOCOL)
    return ok, err
end

function M.send(targetId, pkt)
    if type(pkt) ~= "table" then
        return false, "packet must be a table"
    end
    pkt.seq = nextSeq()
    pkt.ts = pkt.ts or nowMs()
    M.sign(pkt)
    local ok, err = pcall(rednet.send, targetId, pkt, Protocol.PROTOCOL)
    return ok, err
end

function M.receive(timeout)
    local senderId, msg = rednet.receive(Protocol.PROTOCOL, timeout)
    if not senderId then
        return nil, nil
    end
    if not Protocol.validate(msg) then
        return nil, nil
    end
    if not M.verify(msg) then
        return nil, nil
    end
    return senderId, msg
end

M.Watchdog = {}

function M.Watchdog.new(timeoutMs)
    local self = {
        timeoutMs = timeoutMs or 2000,
        peers = {},
    }

    function self:touch(peerId, tsMs)
        self.peers[peerId] = tsMs or nowMs()
    end

    function self:isAlive(peerId, tsMs)
        local last = self.peers[peerId]
        if not last then return false end
        return ((tsMs or nowMs()) - last) <= self.timeoutMs
    end

    function self:isAnyAlive(tsMs)
        local current = tsMs or nowMs()
        for _, last in pairs(self.peers) do
            if (current - last) <= self.timeoutMs then
                return true
            end
        end
        return false
    end

    function self:getStaleIds(tsMs)
        local current = tsMs or nowMs()
        local stale = {}
        for id, last in pairs(self.peers) do
            if (current - last) > self.timeoutMs then
                table.insert(stale, id)
            end
        end
        table.sort(stale)
        return stale
    end

    function self:remove(peerId)
        self.peers[peerId] = nil
    end

    return self
end

return M
