-- tools/install.lua
-- Interactive Terminal GUI & CLI GitHub installer/updater for meka-fusion-control (CC: Tweaked 1.21)
--
-- Interactive TUI (recommended):
--   wget run https://raw.githubusercontent.com/kamrantekkit/meka-fusion-control/master/tools/install.lua
--
-- Direct CLI install:
--   wget run https://raw.githubusercontent.com/kamrantekkit/meka-fusion-control/master/tools/install.lua <role> [--key <secret>]
--
-- After first install:
--   update        (pulls latest files for saved role)
--   update --gui  (reopens TUI to switch role or change network secret)

local DEFAULT_REPO = "kamrantekkit/meka-fusion-control"
local DEFAULT_BRANCH = "master"
local CONFIG_PATH = ".install_config.json"
local SECRET_PATH = ".net_secret.json"

local ROLE_ORDER = {
    "reactor_plc",
    "laser_plc",
    "laser_cubes_plc",
    "facility_rtu",
    "ui_reactor",
    "ui_power",
    "ui_fuel",
    "ui_overview",
    "probe",
}

local isColor = term.isColor and term.isColor() or false

local function setCol(fg, bg)
    if isColor then
        if fg then term.setTextColor(fg) end
        if bg then term.setBackgroundColor(bg) end
    else
        if bg and bg ~= colors.black then
            term.setBackgroundColor(colors.white)
            term.setTextColor(colors.black)
        else
            term.setBackgroundColor(colors.black)
            term.setTextColor(colors.white)
        end
    end
end

local function fit(str, len)
    str = tostring(str or "")
    if len <= 0 then return "" end
    if #str > len then
        if len <= 2 then return str:sub(1, len) end
        return str:sub(1, len - 1) .. "."
    end
    return str .. string.rep(" ", len - #str)
end

local function writeAt(x, y, text, fg, bg)
    term.setCursorPos(x, y)
    setCol(fg, bg)
    term.write(tostring(text or ""))
end

local function loadJson(path)
    if not fs.exists(path) then return {} end
    local f = fs.open(path, "r")
    if not f then return {} end
    local raw = f.readAll()
    f.close()
    local ok, data = pcall(textutils.unserialiseJSON, raw)
    return (ok and type(data) == "table") and data or {}
end

local function saveJson(path, tbl)
    local f = fs.open(path, "w")
    if not f then return false, "Cannot write " .. path end
    f.write(textutils.serialiseJSON(tbl))
    f.close()
    return true, nil
end

local function writeFile(dst, content)
    local dir = fs.getDir(dst)
    if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
    local f = fs.open(dst, "w")
    if not f then return false, "Cannot open for write: " .. dst end
    f.write(content)
    f.close()
    return true, nil
end

local function hasSecret()
    local s = loadJson(SECRET_PATH)
    return type(s.netKey) == "string" and s.netKey ~= ""
end

local function setSecret(key)
    if type(key) == "string" and key ~= "" then
        return saveJson(SECRET_PATH, { netKey = key })
    else
        if fs.exists(SECRET_PATH) then fs.delete(SECRET_PATH) end
        return true, nil
    end
end

local function parseArgs(args, saved)
    local cfg = {
        role = nil,
        savedRole = saved.role,
        repo = saved.repo or DEFAULT_REPO,
        branch = saved.branch or DEFAULT_BRANCH,
        netKey = nil,
        forceGui = false,
        quickUpdate = false,
    }
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--repo" and args[i + 1] then
            cfg.repo = args[i + 1]
            i = i + 2
        elseif a == "--branch" and args[i + 1] then
            cfg.branch = args[i + 1]
            i = i + 2
        elseif a == "--key" and args[i + 1] then
            cfg.netKey = args[i + 1]
            i = i + 2
        elseif a == "--gui" then
            cfg.forceGui = true
            i = i + 1
        elseif a == "--update" then
            cfg.quickUpdate = true
            i = i + 1
        elseif not a:match("^%-%-") then
            cfg.role = a
            i = i + 1
        else
            i = i + 1
        end
    end
    return cfg
end

local function fetchRaw(repo, branch, path)
    local url = string.format(
        "https://raw.githubusercontent.com/%s/%s/%s?t=%s",
        repo, branch, path, tostring(os.epoch("utc"))
    )
    local res, err = http.get(url)
    if not res then return nil, "HTTP failed for " .. path .. ": " .. tostring(err) end
    local code = res.getResponseCode()
    local body = res.readAll()
    res.close()
    if code ~= 200 then return nil, string.format("HTTP %d for %s", code, path) end
    return body, nil
end

local function fetchManifest(repo, branch)
    local raw, err = fetchRaw(repo, branch, "manifest.json")
    if not raw then return nil, err end
    local ok, manifest = pcall(textutils.unserialiseJSON, raw)
    if not ok or type(manifest) ~= "table" or type(manifest.roles) ~= "table" then
        return nil, "Invalid manifest.json format"
    end
    return manifest, nil
end

local function orderedRoles(manifest)
    local list = {}
    local seen = {}
    for _, r in ipairs(ROLE_ORDER) do
        if manifest.roles[r] then
            table.insert(list, r)
            seen[r] = true
        end
    end
    local extras = {}
    for r in pairs(manifest.roles) do
        if not seen[r] then table.insert(extras, r) end
    end
    table.sort(extras)
    for _, r in ipairs(extras) do table.insert(list, r) end
    return list
end

local function performInstall(cfg, manifest, role, progressCb)
    local roleSpec = manifest.roles[role]
    if not roleSpec then
        return false, "Unknown role: " .. tostring(role)
    end

    local files = {}
    for _, entry in ipairs(roleSpec.files or {}) do table.insert(files, entry) end
    table.insert(files, { src = "tools/install.lua", dst = "tools/install.lua" })

    for idx, entry in ipairs(files) do
        if progressCb then progressCb(idx, #files, entry.src, entry.dst) end
        local body, ferr = fetchRaw(cfg.repo, cfg.branch, entry.src)
        if not body then return false, ferr end
        local wok, werr = writeFile(entry.dst, body)
        if not wok then return false, werr end
    end

    saveJson(CONFIG_PATH, { role = role, repo = cfg.repo, branch = cfg.branch })
    if cfg.netKey then
        setSecret(cfg.netKey)
    end
    writeFile("update.lua", 'local args = { ... }\nif #args == 0 then shell.run("tools/install.lua", "--update") else shell.run("tools/install.lua", ...) end\n')
    return true, string.format("Installed %d files for '%s'", #files, role)
end

-- =========================================================================
-- Interactive Terminal GUI
-- =========================================================================

local function drawHeader(title, rightText)
    local w = term.getSize()
    writeAt(1, 1, string.rep(" ", w), colors.lime, colors.gray)
    writeAt(2, 1, title, colors.lime, colors.gray)
    if rightText and #rightText > 0 then
        writeAt(math.max(2, w - #rightText), 1, rightText, colors.white, colors.gray)
    end
end

local function promptSecretGui()
    local w, h = term.getSize()
    setCol(colors.white, colors.black)
    term.clear()
    drawHeader("NETWORK SECRET SETUP", hasSecret() and "[SET]" or "[OPEN]")

    writeAt(2, 3, "Set shared Rednet password (.net_secret.json)", colors.cyan, colors.black)
    writeAt(2, 4, "Use the SAME secret on all 8+ computers.", colors.lightGray, colors.black)
    writeAt(2, 5, "Leave blank and press Enter to CLEAR secret.", colors.lightGray, colors.black)

    writeAt(2, 7, "New Secret: ", colors.white, colors.black)
    term.setCursorPos(14, 7)
    local s1 = read("*") or ""

    if s1 == "" then
        setSecret(nil)
        return "Network secret CLEARED (open Rednet)"
    end

    writeAt(2, 9, "Confirm:    ", colors.white, colors.black)
    term.setCursorPos(14, 9)
    local s2 = read("*") or ""

    if s1 ~= s2 then
        writeAt(2, 11, "Secrets did not match! Press any key...", colors.red, colors.black)
        os.pullEvent("key")
        return "Secret unchanged (mismatch)"
    end

    setSecret(s1)
    writeAt(2, h, fit(" Saved to " .. SECRET_PATH, w), colors.lime, colors.gray)
    sleep(0.6)
    return "Network secret UPDATED"
end

local function promptRepoGui(cfg)
    setCol(colors.white, colors.black)
    term.clear()
    drawHeader("REPOSITORY SETTINGS", "")

    writeAt(2, 3, "Current Repo:   " .. cfg.repo, colors.lightGray, colors.black)
    writeAt(2, 4, "Current Branch: " .. cfg.branch, colors.lightGray, colors.black)
    writeAt(2, 6, "New Repo (Enter to keep):", colors.white, colors.black)
    term.setCursorPos(2, 7)
    local r = read() or ""
    if r ~= "" then cfg.repo = r end

    writeAt(2, 9, "New Branch (Enter to keep):", colors.white, colors.black)
    term.setCursorPos(2, 10)
    local b = read() or ""
    if b ~= "" then cfg.branch = b end
    return "Repo set to " .. cfg.repo .. " (" .. cfg.branch .. ")"
end

local function runGui(cfg)
    local statusMsg = "Fetching manifest..."
    local manifest, merr = fetchManifest(cfg.repo, cfg.branch)
    if not manifest then
        statusMsg = "ERR: " .. tostring(merr)
    else
        statusMsg = "Select a role and press Enter (or click)."
    end

    local roles = manifest and orderedRoles(manifest) or {}
    local selected = 1
    for idx, r in ipairs(roles) do
        if r == (cfg.role or cfg.savedRole) then
            selected = idx
            break
        end
    end

    local scroll = 0

    while true do
        local w, h = term.getSize()
        local listTop = 6
        local listBottom = h - 4
        local visibleRows = math.max(1, listBottom - listTop + 1)

        if selected - 1 < scroll then scroll = selected - 1 end
        if selected - scroll > visibleRows then scroll = selected - visibleRows end

        setCol(colors.white, colors.black)
        term.clear()
        drawHeader("MEKA-FUSION INSTALLER", "v1.0")

        -- Settings summary bar
        local secSet = hasSecret()
        writeAt(2, 2, fit("Repo: " .. cfg.repo .. " (" .. cfg.branch .. ")", w - 2), colors.lightGray, colors.black)
        writeAt(2, 3, "Secret: ", colors.lightGray, colors.black)
        writeAt(10, 3, secSet and " SET (SIGNED) " or " NOT SET (OPEN) ",
            secSet and colors.black or colors.white,
            secSet and colors.lime or colors.orange)
        if cfg.savedRole then
            writeAt(28, 3, fit("Cur:" .. cfg.savedRole, w - 28), colors.cyan, colors.black)
        end
        writeAt(1, 4, string.rep("-", w), colors.gray, colors.black)
        writeAt(2, 5, "SELECT ROLE:", colors.yellow, colors.black)

        -- Role list
        if #roles == 0 then
            writeAt(2, listTop, "No manifest loaded. Press [R] to set Repo.", colors.red, colors.black)
        else
            for row = 1, visibleRows do
                local idx = scroll + row
                local r = roles[idx]
                if not r then break end
                local y = listTop + row - 1
                local isSel = (idx == selected)
                local desc = (manifest.roles[r] and manifest.roles[r].description) or ""
                local line = string.format(" %-15s %s", r, desc)
                writeAt(1, y, fit(line, w),
                    isSel and colors.black or colors.white,
                    isSel and colors.lime or colors.black)
            end
        end

        -- Action buttons bar
        local btnY = h - 2
        writeAt(1, h - 3, string.rep("-", w), colors.gray, colors.black)
        local buttons = {}
        local function drawBtn(x, label, id, fg, bg)
            writeAt(x, btnY, label, fg, bg)
            table.insert(buttons, { x1 = x, x2 = x + #label - 1, y = btnY, id = id })
            return x + #label + 1
        end

        local bx = 2
        bx = drawBtn(bx, " [Enter] Install ", "INSTALL", colors.black, colors.lime)
        bx = drawBtn(bx, " [S] Secret ", "SECRET", colors.black, colors.cyan)
        bx = drawBtn(bx, " [R] Repo ", "REPO", colors.white, colors.gray)
        drawBtn(bx, " [Q] Quit ", "QUIT", colors.white, colors.red)

        -- Status line
        writeAt(1, h, fit(" " .. statusMsg, w), colors.yellow, colors.gray)

        local ev, p1, p2, p3 = os.pullEvent()
        local action = nil

        if ev == "key" then
            if p1 == keys.up and selected > 1 then
                selected = selected - 1
            elseif p1 == keys.down and selected < #roles then
                selected = selected + 1
            elseif p1 == keys.enter and #roles > 0 then
                action = "INSTALL"
            elseif p1 == keys.s then
                action = "SECRET"
            elseif p1 == keys.r then
                action = "REPO"
            elseif p1 == keys.q then
                action = "QUIT"
            end
        elseif ev == "mouse_click" then
            local mx, my = p2, p3
            if my >= listTop and my <= listBottom then
                local idx = scroll + (my - listTop) + 1
                if roles[idx] then
                    if idx == selected then
                        action = "INSTALL"
                    else
                        selected = idx
                    end
                end
            elseif my == btnY then
                for _, b in ipairs(buttons) do
                    if mx >= b.x1 and mx <= b.x2 then
                        action = b.id
                        break
                    end
                end
            end
        elseif ev == "mouse_scroll" then
            if p1 > 0 and selected < #roles then selected = selected + 1
            elseif p1 < 0 and selected > 1 then selected = selected - 1 end
        end

        if action == "QUIT" then
            setCol(colors.white, colors.black)
            term.clear()
            term.setCursorPos(1, 1)
            print("Installer exited.")
            return
        elseif action == "SECRET" then
            statusMsg = promptSecretGui()
        elseif action == "REPO" then
            statusMsg = promptRepoGui(cfg)
            manifest, merr = fetchManifest(cfg.repo, cfg.branch)
            if manifest then
                roles = orderedRoles(manifest)
                selected = math.min(selected, math.max(1, #roles))
            else
                roles = {}
                statusMsg = "ERR: " .. tostring(merr)
            end
        elseif action == "INSTALL" and roles[selected] then
            local targetRole = roles[selected]
            if targetRole ~= "probe" and not hasSecret() then
                statusMsg = promptSecretGui()
            end

            setCol(colors.white, colors.black)
            term.clear()
            drawHeader("INSTALLING: " .. targetRole, cfg.branch)
            local ok, msg = performInstall(cfg, manifest, targetRole, function(idx, total, src, dst)
                local barW = math.max(10, w - 12)
                local filled = math.floor((idx / total) * barW + 0.5)
                local bar = "[" .. string.rep("#", filled) .. string.rep(".", barW - filled) .. "]"
                writeAt(2, 4, fit("Downloading " .. idx .. "/" .. total .. "...", w - 2), colors.cyan, colors.black)
                writeAt(2, 5, bar, colors.lime, colors.black)
                writeAt(2, 7, fit("GET " .. src .. " -> " .. dst, w - 2), colors.lightGray, colors.black)
            end)

            if ok then
                cfg.savedRole = targetRole
                writeAt(2, 9, fit("SUCCESS: " .. msg, w - 2), colors.lime, colors.black)
                writeAt(2, 11, "Run 'update' anytime to pull updates.", colors.lightGray, colors.black)
                writeAt(2, 13, "Reboot now? [Y/n]: ", colors.yellow, colors.black)
                local _, key = os.pullEvent("key")
                if key ~= keys.n then
                    os.reboot()
                end
                statusMsg = "Installed '" .. targetRole .. "'! Reboot to start."
            else
                writeAt(2, 9, fit("FAILED: " .. tostring(msg), w - 2), colors.red, colors.black)
                writeAt(2, 11, "Press any key to return...", colors.lightGray, colors.black)
                os.pullEvent("key")
                statusMsg = "Install failed: " .. tostring(msg)
            end
        end
    end
end

-- =========================================================================
-- CLI Entrypoint
-- =========================================================================

local function main(...)
    if not http then
        printError("HTTP API is disabled on this server/computer.")
        return
    end

    local saved = loadJson(CONFIG_PATH)
    local cfg = parseArgs({ ... }, saved)

    -- Interactive GUI when run with no role (or --gui), unless --update is passed
    if cfg.forceGui or (not cfg.role and not cfg.quickUpdate) then
        runGui(cfg)
        return
    end

    local role = cfg.role or cfg.savedRole
    if not role or role == "" then
        runGui(cfg)
        return
    end

    print(string.format("Fetching manifest from %s (%s)...", cfg.repo, cfg.branch))
    local manifest, err = fetchManifest(cfg.repo, cfg.branch)
    if not manifest then printError(err); return end

    print(string.format("Installing role '%s'...", role))
    local ok, msg = performInstall(cfg, manifest, role, function(idx, total, src, dst)
        print(string.format("  [%d/%d] %s -> %s", idx, total, src, dst))
    end)
    if not ok then printError(msg); return end

    if role ~= "probe" and not hasSecret() then
        write("Network password (Enter to skip): ")
        local entered = read("*")
        if entered and entered ~= "" then
            setSecret(entered)
            print("Saved network password to " .. SECRET_PATH)
        end
    end

    print("Done! " .. msg)
    print("Run 'update' to pull updates, or 'update --gui' to change role/secret.")
end

main(...)
