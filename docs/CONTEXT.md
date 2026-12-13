# Project Context

## Overview
Describe the goal of **{{PROJECT_NAME}}**, the Minecraft 1.21 mod stack (**{{MOD_STACK}}**), and the primary safety/automation requirements here.

---

## System Topology

```text
  [Target Mod Peripherals] + [redstone_relay SCRAM]
                     │
                     ▼
         ┌───────────────────────┐
         │  Controller Node(s)   │  (controller/)
         │  - Sensor polling     │
         │  - Safety interlocks  │
         │  - Fail-safe SCRAM    │
         └───────────┬───────────┘
                     │  rednet (signed TELEMETRY / ALERT / CMD)
                     ▼
         ┌───────────────────────┐
         │  Monitor Console      │  (monitor/)
         │  - Live telemetry UI  │
         │  - Touch controls     │
         │  - Optional alerts    │
         └───────────────────────┘
```

---

## Mod Integration References
- **CC: Tweaked (1.21):** [docs/mods/cc-tweaked-1.21.md](mods/cc-tweaked-1.21.md)
- **Target Mod(s):** Add verified `probe_dump.json` docs under `docs/mods/` (e.g., `docs/mods/mekanism-1.21.md`).

---

## Development & Verification Workflow
- **Local Testing:** Run `powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"` to execute `sim/run_sim.lua` headlessly in CraftOS-PC.
- **In-Game Deployment:** Push to GitHub and run `tools/install.lua <role>` on each computer (then `update` for future pulls).
