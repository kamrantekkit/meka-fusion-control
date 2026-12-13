-- common/config.lua
-- JSON configuration loader/saver with recursive default merging.

local M = {}

local function deepCopy(val)
    if type(val) ~= "table" then
        return val
    end
    local copy = {}
    for k, v in pairs(val) do
        copy[k] = deepCopy(v)
    end
    return copy
end

function M.mergeDefaults(target, defaults)
    if type(defaults) ~= "table" then
        return target
    end
    local out = type(target) == "table" and deepCopy(target) or {}
    for k, defVal in pairs(defaults) do
        if out[k] == nil then
            out[k] = deepCopy(defVal)
        elseif type(out[k]) == "table" and type(defVal) == "table" then
            local isArray = (#defVal > 0) or (#out[k] > 0)
            if not isArray then
                out[k] = M.mergeDefaults(out[k], defVal)
            end
        end
    end
    return out
end

function M.save(path, tbl)
    local dir = fs.getDir(path)
    if dir ~= "" and not fs.exists(dir) then
        fs.makeDir(dir)
    end
    local ok, encoded = pcall(textutils.serialiseJSON, tbl)
    if not ok then
        return false, "JSON encode failed: " .. tostring(encoded)
    end
    local f = fs.open(path, "w")
    if not f then
        return false, "Cannot open file for write: " .. tostring(path)
    end
    f.write(encoded)
    f.close()
    return true, nil
end

function M.load(path, defaults)
    if not fs.exists(path) then
        return deepCopy(defaults or {}), false
    end
    local f = fs.open(path, "r")
    if not f then
        return deepCopy(defaults or {}), false
    end
    local raw = f.readAll()
    f.close()

    local ok, decoded = pcall(textutils.unserialiseJSON, raw)
    if not ok or type(decoded) ~= "table" then
        return deepCopy(defaults or {}), false
    end
    return M.mergeDefaults(decoded, defaults or {}), true
end

function M.loadOrCreate(path, defaults)
    local cfg, existed = M.load(path, defaults)
    if not existed then
        M.save(path, cfg)
    end
    return cfg, existed
end

return M
