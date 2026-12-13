# Project Context — Mekanism Fusion Control (`meka-fusion-control`)

## Overview
**`meka-fusion-control`** is a SCADA-Lite operational control and monitoring system for a **Mekanism Fusion Reactor** facility in **Minecraft 1.21** using **CC: Tweaked**, **Mekanism**, and **Mekanism Generators**.

Inspired by the industrial HMI feel of `cc-mek-scada` (simplified for Mekanism Fusion) and the telemetry clarity of `cc-fusionmon`, this system separates **field-level hardware control** from **Control Center displays** so operator UI rendering never interferes with ignition sequences, throttling, or fail-safe shutdowns.

### Facility Subsystems
1. **Fusion Reactor** — Fusion Reactor Logic Adapter, **9 Laser Emitters → 3 Laser Amplifiers** (only the **final Laser Amplifier** is monitored; `READY` at **≥ 400 MFE / 1 GJ**), Hohlraum slot, and `redstone_relay` for automated laser ignition pulse & emergency fuel cut. Transfers heat to the Thermoelectric Boiler via Thermodynamic Conductors.
2. **Power Generation & Storage (Boiler → Turbine → Matrix)** — **Thermoelectric Boiler** (Boiler Valve), **Industrial Steam Turbine(s)** (Turbine Valve), and **Induction Matrix** (Induction Port).
3. **Fuel Production & Storage** — Deuterium production chain (Electric Pumps, Electrolytic Separators) + Deuterium and Tritium **Chemical Tanks**. Separate Deuterium & Tritium injection (`injectionRate` 2–98, even steps) with built-in telemetry support for optional D-T Fuel premixing in the future.

---

## System Topology (Option A — SCADA-Lite)

```text
  [Fusion Logic Adapter]    [Final Laser Amplifier]      [Energy Cubes -> 9 Emitters]
            │                         │                                │
            ▼                         ▼                                ▼
  ┌───────────────────┐     ┌───────────────────┐          ┌───────────────────────┐
  │   reactor_plc     │     │     laser_plc     │          │    laser_cubes_plc    │
  │ - Ignition FSM    │     │ - 400 MFE READY   │          │ - Energy Cube PREP    │
  │ - Injection/Auto  │     │ - Beam FIRE pulse │          │ - Auto-OFF at 400 MFE │
  │ - Watchdog/E-STOP │     │ - Hold safe       │          │ - Watchdog fail-safe  │
  └─────────┬─────────┘     └─────────┬─────────┘          └───────────┬───────────┘
            └─────────────────────────┴────────────────────────────────┘
                                      │
  [Boiler Valve] + [Turbine Valve] + [Induction Port] + [Chemical Tanks / Separators / SNAs]
                                  │ (wired modem)
                                  ▼
                    ┌───────────────────────────┐
                    │  Field Node: facility_rtu │  (controller/)
                    │  - Power & Fuel polling   │  (can split into power_rtu +
                    │  - Turbine dump control   │   fuel_rtu if in far chunks)
                    └─────────────┬─────────────┘
                                  │
                   Signed Rednet (protocol: mek_fusion_v1)
                   TELEMETRY / ALERT / CMD (common/net.lua)
                                  │
        ┌─────────────────────────┼─────────────────────────┐
        ▼                         ▼                         ▼
 ┌──────────────┐          ┌──────────────┐          ┌──────────────┐
 │ Console 1    │          │ Console 2    │          │ Console 3    │
 │ Reactor Mgmt │          │ Power Mgmt   │          │ Fuel Prod    │
 │ (2x2 Mon)    │          │ (1x3 Mon)    │          │ (1x3 Mon)    │
 └──────────────┘          └──────────────┘          └──────────────┘
                                  │
                                  ▼
                           ┌──────────────┐
                           │ Console 4    │
                           │ Overall C2   │
                           │ (2x2 Mon)    │
                           └──────────────┘
```

### Control Center Monitor Assignments
Layouts are responsive to `win.getSize()` at `textScale = 0.5`:
- **2× `2x2` Monitors** (~39×26 chars at scale `0.5`) — Assigned to the two richest interactive consoles:
  1. **Console 1 — Reactor Management (`ui_reactor`):** Ignition checklist & one-button IGNITE, SHUTDOWN/E-STOP, Injection Rate (`-10/-2/+2/+10`), `MANUAL` / `AUTO-LOAD` toggle, temps, final Laser Amplifier charge (`READY` ≥ 400 MFE), hohlraum, internal D/T/D-T & water/steam buffers.
  2. **Console 4 — Overall Status / Master C2 (`ui_overview`):** Facility-wide summary cards (Reactor, Power, Fuel), SCADA annunciator alarm panel, node online/heartbeat badges, Master `E-STOP`, and global mode toggle.
- **2× `3x1` Horizontal Monitors** (~57×10 chars at scale `0.5`) — Wide multi-panel horizontal layouts:
  3. **Console 2 — Power Management (`ui_power`):** 3-column flow layout (**Boiler → Turbine → Battery**): Left: Boiler temp, boil rate (mB/t), water % & steam % bars. Middle: Industrial Turbine generation (FE/t), steam flow/max %, Dump Mode touch buttons (`IDLE` / `EXC` / `DMP`). Right: Induction Matrix charge %, Stored/Max FE, net In/Out FE/t, time-to-full/empty.
  4. **Console 3 — Fuel Production (`ui_fuel`):** 2-column layout: Left: Deuterium Chemical Tank levels + Electrolytic Separator / Pump status. Right: Tritium Chemical Tank levels, burn rate vs. reserve autonomy timer, optional D-T buffer.

---

## Operational & Safety Design
- **Guided One-Button Ignition (`reactor_plc` FSM):**
  1. Verify pre-flight checks: Reactor formed, Hohlraum present/filled, Laser Amplifier energy ≥ configured ignition threshold (default `1 GJ` / `400 MFE`), Deuterium & Tritium available.
  2. Set startup injection rate (default `2` mB/t, or configured value).
  3. Pulse `redstone_relay` to fire the Laser Amplifier (configurable pulse duration, e.g., `0.5s`).
  4. Wait up to `5s` for `isIgnited() == true`; report exact pass/fail reason to HMIs.
- **Auto-Load Throttling (`AUTO-LOAD` mode):**
  - Scales `injectionRate` (even steps `2..98`) based on Induction Matrix charge % and Fuel reserve floor.
  - **Anti-Flameout Idle:** When battery exceeds high threshold (e.g., `90%`), drops to idle `2 mB/t` instead of `0` so the reactor stays ignited and doesn't consume another Hohlraum.
  - **Fuel Protection:** Throttles down to `2 mB/t` and raises a `WARN` / `CRITICAL` alert if Deuterium or Tritium tank % drops below safety floor.
- **Fail-Safe E-STOP & Watchdog:**
  - `EMERGENCY_STOP` sets `injectionRate = 0`, disarms laser relay (`false`), and optionally activates a fuel-cutoff `redstone_relay`.
  - Safe state enforced on boot and on `Ctrl+T` termination.
  - Heartbeat `Watchdog` detects stale/offline field nodes and raises `NODE OFFLINE` on the Overall Status annunciator.

---

## Mod Integration References
- **CC: Tweaked (1.21):** [docs/mods/cc-tweaked-1.21.md](mods/cc-tweaked-1.21.md)
- **Mekanism (1.21):** `docs/mods/mekanism-1.21.md` *(to be populated from Stage 0 `probe_dump.json`)*

---

## Development & Verification Workflow
- **Local Testing:** Run `powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"` to execute `sim/run_sim.lua` headlessly in CraftOS-PC (testing protocol, ignition FSM, auto-load logic, and all 4 monitor layouts at `2x2` and `1x3` dimensions).
- **In-Game Deployment:** Push to GitHub and run `tools/install.lua <role>` on each computer (then `update` for future pulls).
