# AGENTS.md — CC: Tweaked (MC 1.21) Project Guide for AI Assistants

> **Template Instructions:** Replace `{{PROJECT_NAME}}`, `{{MOD_STACK}}`, and `{{REPO}}` when starting a new project from this template.

This repository is a multi-computer **{{PROJECT_NAME}}** system built for **Minecraft 1.21** using **CC: Tweaked** and **{{MOD_STACK}}**.

---

## 1. Target Platform & Runtime Rules
- **Minecraft:** `1.21`
- **CC: Tweaked (ComputerCraft):** Lua **5.2** runtime (Cobalt VM).
  - Do **not** use Lua 5.3+ features (e.g., bitwise operators `&`, `|`, `~`, `//` integer division) — use `bit32` and `math.floor()` instead.
  - Remember: in CC: Tweaked, `dofile()` runs in `_G` without `package`/`require`; use `require()` or `shell.run()` for modular scripts.
- **1.21 Mod Notes:**
  - Use CC: Tweaked's native **`redstone_relay`** for networked redstone I/O (Advanced Peripherals removed `redstoneIntegrator` in `1.21.1-0.7.50b`).
  - Advanced Peripherals 1.21+ peripheral types use **`snake_case`** (`player_detector`, `chat_box`, `block_reader`, `inventory_manager`).

---

## 2. Repository Layout
```text
{{PROJECT_NAME}}/
├── AGENTS.md           # Project rules & current status for AI assistants
├── README.md           # Quick-start & GitHub install instructions
├── manifest.json       # Role-to-file mapping consumed by tools/install.lua
├── .luarc.json         # LuaLS config (Lua 5.2 + CC: Tweaked globals)
├── common/             # Shared pure libraries (protocol, config, net, ui_util)
├── controller/         # Hardware control / safety interlock node(s)
├── monitor/            # Central C2 / telemetry touchscreen monitor node
├── sim/                # CraftOS-PC local simulator, mock peripherals & unit tests
├── tools/              # GitHub installer (install.lua), Stage 0 probe (probe.lua), test.ps1
└── docs/
    ├── PLAN.md         # Multi-stage implementation plan & Progress Tracker
    ├── CONTEXT.md      # System architecture, topology, and live status
    └── mods/           # Mod-specific CC: Tweaked integration docs & probe dumps
```

---

## 3. Core Engineering Rules
1. **Stage 0 Probe First (Verify Before Assuming Mod APIs):**
   - Always run `tools/probe.lua` in-game against all target mod blocks (Mekanism, Create, Advanced Peripherals, etc.) and document the exact verified peripheral types, methods, and sample outputs in `docs/mods/` before writing hardware-facing code.
2. **Strict Role Separation & Fail-Safe Defaults:**
   - Separate hardware polling/safety control (`controller/`) from monitor UI rendering (`monitor/`) so UI work never blocks safety interlocks.
   - Always include a heartbeat **Watchdog** (`common/net.lua`) and physical redstone kill-switch / SCRAM fallback (`redstone_relay` or local `rs`) that defaults to a **safe state** on timeout, boot, or `Ctrl+T` exit.
3. **Keep `manifest.json` in Sync:**
   - Whenever adding or renaming any Lua file used in-game, update `manifest.json` so `tools/install.lua` and `update` pull it automatically.
4. **Local Testing with CraftOS-PC:**
   - Build and test protocol logic, safety interlocks, and UI rendering in `sim/` using **CraftOS-PC** (`powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"`) before deploying to Minecraft.
5. **Keep Context & Plan Docs Up to Date:**
   - After completing any milestone, adding modules, or capturing new hardware probe data, immediately update `docs/CONTEXT.md`, `docs/PLAN.md` (including its Progress Tracker), and `docs/mods/`.
6. **Conventional Commits:**
   - Commit logical units of work using **Conventional Commits** (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`, `test:`, with optional scope like `feat(controller):`, `test(sim):`).

---

## 4. Coding Conventions (CC: Tweaked Lua 5.2)
- Use `local` everywhere; avoid leaking globals.
- Keep logic modules pure and injectable so CraftOS-PC tests can import and test them without live peripherals.
- Wrap all external peripheral calls in `pcall` so an unloaded chunk or broken cable degrades gracefully instead of crashing.
- Use `window.create()` double-buffering on monitors (`win.setVisible(false)` -> draw -> `win.setVisible(true)`) to eliminate flicker.
- Use `parallel.waitForAny()` for concurrent loops (network listener + control/poll loop + UI touch handler).
- Authenticate networked traffic with `common/net.lua` (`.net_secret.json` or local config `netKey`) whenever using Ender/Wireless Modems on multiplayer servers.

---

## 5. Current Project Status
See `docs/PLAN.md` and `docs/CONTEXT.md`. Currently at **Stage 0 (Template Ready)**:
- Update `DEFAULT_REPO` / `DEFAULT_BRANCH` in `tools/install.lua`, `PROTOCOL` in `common/protocol.lua`, and run `tools/probe.lua` in-game to capture your mod peripheral methods.
