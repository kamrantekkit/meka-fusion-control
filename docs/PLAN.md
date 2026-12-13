# Multi-Stage Implementation Plan

**Project:** {{PROJECT_NAME}} (CC: Tweaked 1.21 + {{MOD_STACK}})

## Progress Tracker

| Stage | Focus | Status | Notes |
| :--- | :--- | :--- | :--- |
| **Stage 0** | Hardware Discovery & CraftOS-PC Simulator | 🟡 In Progress (2/3) | Template & CraftOS-PC harness ready; awaiting in-game `probe_dump.json` |
| **Stage 1** | Shared Protocol, Config & Signed Net (`common/`) | 🟢 Template Ready | Customize `common/protocol.lua` packet schemas for your project |
| **Stage 2** | Controller & Safety Interlocks (`controller/`) | ⚪ Not Started | Pure safety/control logic + hardware wrapper + SCRAM/watchdog |
| **Stage 3** | Monitor C2 / Telemetry UI (`monitor/`) | ⚪ Not Started | Double-buffered `window.create()` touchscreen dashboard |
| **Stage 4** | Upgrades & Polish (Alerts, Remote, Lockdown) | ⚪ Not Started | Optional `chat_box` Toasts, Pocket Remote, `redstone_relay` alarms |

---

## Stage 0: Hardware Discovery & Local Simulation
- [x] Project scaffold, GitHub installer (`tools/install.lua`, `manifest.json`), Stage 0 probe (`tools/probe.lua`), and CraftOS-PC test harness (`sim/`, `tools/test.ps1`).
- [ ] Run `tools/probe.lua` in-game against all target peripherals and record verified types, methods, and sample outputs in `docs/mods/`.
- [ ] Build project-specific mock peripherals in `sim/` matching `probe_dump.json`.

## Stage 1: Shared Protocol & Core Libraries (`common/`)
- [x] `common/config.lua` (JSON config with recursive default merging).
- [x] `common/net.lua` (auto-open modems, `Watchdog`, keyed Lua 5.2 packet auth & replay protection).
- [x] `common/ui_util.lua` (dark C2/industrial palette, header bar, buttons, progress bars, hitboxes).
- [ ] Customize `common/protocol.lua` with project-specific `PROTOCOL` name, `MSG`, `STATE`, and `CMD` schemas.

## Stage 2: Controller & Fail-Safe Interlocks (`controller/`)
- [ ] Pure safety/control evaluator (thresholds, SCRAM/kill-switch, watchdog timeout, fail-safe defaults).
- [ ] Hardware wrapper (`pcall`-guarded peripheral reads/writes + `redstone_relay` physical SCRAM).
- [ ] Live `controller/startup.lua` with concurrent poll/control + `CMD` listener + safe shutdown on `Ctrl+T`.

## Stage 3: Monitor Dashboard (`monitor/`)
- [ ] Double-buffered `window.create()` touchscreen UI (or multi-monitor setup wizard).
- [ ] Live telemetry graphs/gauges, status badges (`OK`/`WARN`/`CRITICAL`), and operator command buttons.

## Stage 4: Optional Upgrades
- [ ] `chat_box` Toast alerts & hidden `$cmd` remote commands.
- [ ] Ender-Modem Pocket Computer companion remote.
- [ ] `redstone_relay` physical alarm sirens / emergency shutoff.
