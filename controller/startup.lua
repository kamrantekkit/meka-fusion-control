-- controller/startup.lua (Starter template - replace after Stage 0 probe)
local Config = require("common.config")
local Net = require("common.net")

local cfg = Config.loadOrCreate("controller_config.json", {
    netKey = "",
    nodeId = "controller_1",
    groupId = "default",
    pollInterval = 0.25,
})

Net.configureSecret(cfg.netKey)
local modems = Net.openAllModems()
print("Controller starter online (" .. cfg.nodeId .. ") | Modems: " .. tostring(#modems))
print("Run 'probe' first to discover your mod peripheral methods!")
