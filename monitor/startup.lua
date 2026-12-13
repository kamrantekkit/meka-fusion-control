-- monitor/startup.lua (Starter template - replace in Stage 3)
local Config = require("common.config")
local Net = require("common.net")

local cfg = Config.loadOrCreate("monitor_config.json", {
    netKey = "",
    textScale = 0.5,
    refreshInterval = 0.25,
})

Net.configureSecret(cfg.netKey)
local modems = Net.openAllModems()
print("Monitor console starter online | Modems: " .. tostring(#modems))
