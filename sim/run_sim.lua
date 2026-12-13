-- sim/run_sim.lua
-- Template self-test runner for CraftOS-PC (verifies common/ libraries & UI helpers).

if package and fs and fs.exists("/repo/common/protocol.lua") then
    package.path = "/repo/?.lua;/repo/?/init.lua;" .. package.path
end

local Protocol = require("common.protocol")
local Config = require("common.config")
local Net = require("common.net")
local UI = require("common.ui_util")
local MockSurface = require("sim.mock_surface")

local function assertTrue(cond, msg)
    if not cond then
        error("TEMPLATE TEST FAILED: " .. tostring(msg), 2)
    end
end

print("=== Running CC: Tweaked Template Self-Tests ===")

-- 1. Protocol
local tPkt = Protocol.makeTelemetry("reactor_1", "power", { temp = 120000000 })
assertTrue(Protocol.validate(tPkt, Protocol.MSG.TELEMETRY), "TELEMETRY should validate")
local cPkt = Protocol.makeCmd(Protocol.CMD.EMERGENCY_STOP, {}, nil, { ts = 50000, seq = 1, senderId = 2 })
assertTrue(Protocol.validate(cPkt, Protocol.MSG.CMD), "CMD should validate")

-- 2. Config recursive default merge
local tmpCfg = "tmp_template_cfg.json"
if fs.exists(tmpCfg) then fs.delete(tmpCfg) end
local cfg = Config.loadOrCreate(tmpCfg, { a = 1, nested = { x = 10, y = 20 } })
assertTrue(cfg.nested.x == 10, "Default load failed")
cfg.nested.x = 42
Config.save(tmpCfg, cfg)
local reloaded = Config.load(tmpCfg, { a = 1, b = 2, nested = { x = 10, y = 20, z = 30 } })
assertTrue(reloaded.b == 2 and reloaded.nested.x == 42 and reloaded.nested.z == 30, "Config merge failed")
fs.delete(tmpCfg)

-- 3. Net signing, tampering, replay & Watchdog
Net.setSecret("template-secret")
Net.sign(cPkt)
assertTrue(Net.verify(cPkt, 50500), "Signed packet should pass")
assertTrue(not Net.verify(cPkt, 50600), "Replayed packet must fail")
Net.setSecret(nil)

local wd = Net.Watchdog.new(2000)
wd:touch("reactor_1", 1000)
assertTrue(wd:isAlive("reactor_1", 2500), "Watchdog should be alive at 1.5s")
assertTrue(not wd:isAlive("reactor_1", 3001), "Watchdog must trip after 2s")

-- 4. UI Util & Mock Surface double-buffered render
local dev = MockSurface.new(60, 20)
local win = window.create(dev, 1, 1, 60, 20, false)
local hb = UI.Hitboxes.new()
win.setVisible(false)
UI.drawHeader(win, "TEMPLATE C2", "OK", "100%")
UI.drawButton(win, hb, 2, 4, "[SCRAM]", "CMD_SCRAM", {}, colors.white, colors.red)
win.setVisible(true)
local act = hb:hit(4, 4)
assertTrue(act == "CMD_SCRAM", "Hitbox dispatch failed")
assertTrue(UI.progressBar(0.5, 6) == "[###...]", "Progress bar format mismatch")

print("ALL TEMPLATE SELF-TESTS PASSED!")
