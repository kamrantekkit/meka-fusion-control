# CC: Tweaked (Minecraft 1.21) — Integration Reference

- **Repository:** https://github.com/cc-tweaked/CC-Tweaked
- **Docs:** https://tweaked.cc/
- **Lua Runtime:** Lua 5.2 (Cobalt VM)

## Key 1.21 APIs & Patterns
- **Networking (`rednet` / `modem`):** Wired Modems for base LAN; Ender Modems for long-range/wireless. Always authenticate Ender-Modem traffic with `common/net.lua` (`.net_secret.json` / `netKey`) on multiplayer servers.
- **Redstone Relay (`redstone_relay`):** Native CC: Tweaked 1.21 networked redstone peripheral (replaces Advanced Peripherals' removed Redstone Integrator). Ideal for physical SCRAM levers, alarm sirens, and fail-safe outputs.
- **Monitors (`monitor`):** Use `mon.setTextScale(0.5)` and `window.create(mon, 1, 1, w, h, false)` double-buffering (`setVisible(false)` -> draw -> `setVisible(true)`) for flicker-free dashboards.
- **Inventories (`inventory`):** Standard `size()`, `list()`, `getItemDetail(slot)`, `pushItems()`, `pullItems()`.
- **HTTP (`http`):** Powers `tools/install.lua` and `update` from GitHub raw URLs.
