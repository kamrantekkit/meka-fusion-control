# Multi-Stage Implementation Plan

**Project:** `meka-fusion-control` (CC: Tweaked 1.21 + Mekanism & Mekanism Generators)

## Progress Tracker

| Stage | Focus | Status | Notes |
| :--- | :--- | :--- | :--- |
| **Stage 0** | Hardware Discovery & CraftOS-PC Simulator | 🟢 Complete | `probe_dump.json` documented in `docs/mods/mekanism-1.21.md`; `sim/mock_mekanism.lua` built |
| **Stage 1** | Shared Protocol, Formatters & Signed Net (`common/`) | 🟢 Complete | `mek_fusion_v1` protocol + `common/fmt.lua` verified in CraftOS-PC |
| **Stage 2** | Field Nodes: `reactor_plc` & `facility_rtu` (`controller/`) | 🟢 Complete | Ignition FSM, auto-load throttle, Boiler/Turbine/Matrix/Fuel RTU verified (94 assertions) |
| **Stage 3** | 4 Control Center Consoles (`monitor/`) + Split Laser PLCs | 🟢 Complete | `laser_plc` + `laser_cubes_plc`, `hmi_base`, `ui_reactor`, `ui_power`, `ui_fuel`, `ui_overview` (120 assertions) |
| **Stage 4** | Upgrades & Polish (Alerts, Pocket Remote, D-T Premix) | ⚪ Not Started | Optional `chat_box` alerts, Pocket C2, physical `redstone_relay` sirens |

---

## Stage 0: Hardware Discovery & Local Simulation
- [x] Project scaffold, GitHub installer (`tools/install.lua`, `manifest.json`), Stage 0 probe (`tools/probe.lua`), and CraftOS-PC test harness (`sim/`, `tools/test.ps1`).
- [x] Lock in SCADA-Lite architecture (Option A: `reactor_plc` + `facility_rtu` → 4 HMIs on 2× `2x2` and 2× `1x3` monitors) in `docs/CONTEXT.md` & `docs/PLAN.md`.
- [x] Run `tools/probe.lua` in-game against all target Mekanism 1.21 blocks (Fusion Reactor Logic Adapter, Laser Amplifier, Thermoelectric Boiler Valve, Industrial Turbine Valve, Induction Port, Chemical Tanks, Electrolytic Separators, Solar Neutron Activator, `redstone_relay`) and record verified peripheral types, methods, and sample outputs in `docs/mods/mekanism-1.21.md`.
- [x] Build Mekanism mock peripherals in `sim/mock_mekanism.lua` matching `probe_dump.json`.

---

## Stage 1: Shared Protocol, Formatters & Core Libraries (`common/`)
- [x] `common/config.lua` (JSON config with recursive default merging).
- [x] `common/net.lua` (auto-open modems, `Watchdog`, keyed Lua 5.2 packet auth & replay protection).
- [x] `common/ui_util.lua` (dark SCADA palette, header bar, buttons, progress bars, hitboxes).
- [x] Create `common/fmt.lua` — pure unit formatting helpers:
  - Joules → FE conversion (`1 FE = 2.5 J`, configurable), auto-scaling (`FE`, `kFE`, `MFE`, `GFE`, `TFE`).
  - Chemical/Fluid formatting (`mB`, `B`, `kB`, `MB`).
  - Temperature formatting (`K`, `kK`, `MK`) and duration formatting (`12m`, `3h 45m`, `>99h`).
- [x] Customize `common/protocol.lua` for `PROTOCOL = "mek_fusion_v1"`:
  - `SUBSYSTEM`: `REACTOR`, `POWER`, `FUEL`.
  - `MODE`: `MANUAL`, `AUTO`.
  - `IGNITE_STATE`: `IDLE`, `CHECKING`, `FIRING`, `VERIFYING`, `FAILED`, `IGNITED`.
  - `CMD`: `IGNITE`, `SHUTDOWN`, `SET_INJECTION_RATE`, `SET_MODE`, `SET_AUTO_THRESHOLDS`, `SET_TURBINE_DUMP_MODE`, `EMERGENCY_STOP`, `REQUEST_STATUS`.
  - Structured telemetry schemas for `reactor`, `power` (thermoelectric boiler + turbines + induction matrix), and `fuel` (Deuterium tanks/machines, Tritium tanks, optional D-T buffer).

---

## Stage 2: Field Nodes — `reactor_plc` & `facility_rtu` (`controller/`)
- [x] **Pure Control Logic (`controller/reactor_logic.lua`)** (100% testable in CraftOS-PC):
  - **Guided Ignition FSM:** Pre-flight checks (formed, Hohlraum present, final Laser Amplifier charge ≥ `400 MFE` / `1 GJ` = `READY`, D & T available) → set startup injection rate → fire laser pulse → verify `isIgnited()` with timeout and clear failure reason.
  - **Auto-Load Throttler:** Computes target even injection rate (`2..98`) from Induction Matrix fill % and Deuterium/Tritium reserve floors (hysteresis to avoid rapid oscillation; idles at `2 mB/t` when battery full to avoid flameout).
  - **Safety & Alarm Evaluator:** Generates severity (`OK`/`WARN`/`CRITICAL`) and annunciator flags (`LOW_DEUTERIUM`, `LOW_TRITIUM`, `NO_HOHLRAUM`, `LASER_CHARGING`, `BOILER_WATER_LOW`, `BOILER_STEAM_FULL`, `TURBINE_MAX`, `BATTERY_FULL`, etc.).
- [x] **Reactor PLC Hardware Wrapper (`controller/reactor_hw.lua`) & Entrypoint (`controller/reactor_plc.lua`)**:
  - `pcall`-wrapped reads/writes to Fusion Reactor Logic Adapter, Laser Amplifier, and `redstone_relay` (laser trigger + optional fuel/E-STOP relay).
  - Concurrent `parallel.waitForAny`: fast poll/control loop (`0.5s`) + signed `CMD` listener + `POWER`/`FUEL` telemetry listener (for `AUTO-LOAD`) + safe shutdown on `Ctrl+T`.
- [x] **Facility RTU Hardware Wrapper (`controller/facility_hw.lua`) & Entrypoint (`controller/facility_rtu.lua`)**:
  - Auto-discovers (or config-binds) Thermoelectric Boiler Valve, Industrial Turbine Valve(s), Induction Port, Chemical Tanks (grouped by stored chemical: Deuterium / Tritium / D-T), and Deuterium/Tritium production machines (Electrolytic Separators, Solar Neutron Activators).
  - Broadcasts `POWER` and `FUEL` telemetry packets; handles `SET_TURBINE_DUMP_MODE` commands.
  - Supports running as one combined `facility_rtu` or split `power_rtu` / `fuel_rtu` via config.
- [x] Unit & integration tests in `sim/` covering ignition pass/fail cases, auto-load scaling, anti-flameout idle, fuel floor protection, and E-STOP.

---

## Stage 3: 4 Control Center HMI Consoles (`monitor/`) + Dedicated `laser_plc`
- [x] Split Laser Ignition PLCs (`controller/laser_hw.lua`, `controller/laser_plc.lua`, `controller/laser_cubes_hw.lua`, `controller/laser_cubes_plc.lua`):
  - `laser_plc`: Monitors ONLY the final Laser Amplifier (`>= 400 MFE / 1 GJ` = `READY`) and pulses the ignition beam on `FIRE_LASER` from `reactor_plc`.
  - `laser_cubes_plc`: Controls the Energy Cubes (`*EnergyCube`) feeding the 9 laser emitters during `PREP_LASER`, auto-stops charging once `laser_plc` reports `READY` (or if `laser_plc` link drops).
- [x] Shared monitor framework (`monitor/hmi_base.lua`):
  - Double-buffered `window.create()` rendering at `textScale = 0.5`.
  - Rednet telemetry cache + per-node `Watchdog` staleness tracking (`NODE OFFLINE`).
  - Command dispatch with `CMD_ACK` toast feedback banner.
- [x] **Console 1 — Reactor Management (`monitor/ui_reactor.lua`, `2x2` monitor):**
  - Dynamic workflow: OFF → `[ PREP LASER ]` → `[ CANCEL PREP ]` + 400 MFE charge bar → `[ START REACTOR ]` appears once READY → ON (`[ STOP REACTOR ]`, `MANUAL/AUTO`, `-10/-2/+2/+10` injection rate).
  - Plasma & Case temp, Hohlraum & Energy Cube status, internal Deuterium/Tritium/D-T buffer bars.
- [x] **Console 2 — Power Management (`monitor/ui_power.lua`, `3x1` horizontal monitor):**
  - 3-column energy-flow layout (**Boiler → Turbine → Battery**):
    - Col 1 (Thermoelectric Boiler): Temp (`K`), Boil Rate (`mB/t`), Water % bar, Steam % bar.
    - Col 2 (Industrial Turbine): Generation (`FE/t`), Steam flow / max flow bar, touch buttons for Dump Mode (`IDL` / `EXC` / `DMP`).
    - Col 3 (Induction Matrix): Charge % bar, Stored / Max (`FE`), Net `+/- FE/t`, estimated time to full / empty.
- [x] **Console 3 — Fuel Production (`monitor/ui_fuel.lua`, `3x1` horizontal monitor):**
  - Left panel (Deuterium): Storage total & fill % bar + Electrolytic Separator active count & Heavy Water buffer.
  - Right panel (Tritium): Storage total & fill % bar + live burn rate & estimated runtime remaining + Solar Neutron Activator status (+ optional D-T Fuel buffer readout).
- [x] **Console 4 — Overall Status / Master C2 (`monitor/ui_overview.lua`, `2x2` monitor):**
  - Top-level KPIs: Reactor state + temp + rate, Power FE/t + Battery %, Fuel D/T % + runtime.
  - **SCADA Annunciator Grid:** Color-coded status/alarm tiles (`IGNITED`, `LSR RDY`, `HOHLRAUM`, `LOW DEUT`, `LOW TRIT`, `BATT FULL`, `BLR H2O`, `BLR STM`, `TURB MAX`, `PLC LINK`, `LSR LINK`, `RTU LINK`).
  - Global `MANUAL / AUTO` toggle + 2-tap guarded `MASTER E-STOP` button.
- [x] Updated `manifest.json` with all 9 roles (`probe`, `reactor_plc`, `laser_plc`, `laser_cubes_plc`, `facility_rtu`, `ui_reactor`, `ui_power`, `ui_fuel`, `ui_overview`) and verified all 4 UIs + split laser PLCs in CraftOS-PC (`sim/`, 120 assertions passing).

---

## Stage 4: Upgrades & Polish (Optional)
- [ ] `chat_box` toast alerts for critical events (flameout, low Tritium, node offline).
- [ ] Ender-Modem Pocket Computer companion remote (read-only status + E-STOP).
- [ ] `redstone_relay` physical alarm sirens / beacon lights in the Control Center.
- [ ] D-T Fuel premix injection mode support when ready.
