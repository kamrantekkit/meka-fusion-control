# meka-fusion-control (CC: Tweaked 1.21)

A SCADA-Lite operational control and monitoring system for a **Mekanism Fusion Reactor** facility in **Minecraft 1.21** (**CC: Tweaked** + **Mekanism** + **Mekanism Generators**).

- **4 Field Computers:** Separate hardware control for the Reactor, final Laser Amplifier, Laser Energy Cubes, and Facility Power/Fuel machinery.
- **4 Control Center Consoles:** Touchscreen HMIs for Reactor Management (`2x2`), Power Management (`3x1` horizontal), Fuel Production (`3x1` horizontal), and Overall C2 Status (`2x2`).
- **Automated Ignition Prep:** Dedicated Energy Cube PREP flow charges the final Laser Amplifier to **400 MFE (`1 GJ`)**, automatically stops charging, and reveals the **START REACTOR** button.

---

## What Needs to Be Connected to What

Every computer needs a **Wireless or Ender Modem** (or a shared Wired Modem network) to talk to the rest of the system over Rednet (`mek_fusion_v1`). Use the **same network password** on all 8 computers.

### Field Computers (4)

| Computer / Role | Connect via Wired Modem (or place adjacent) | Notes |
| :--- | :--- | :--- |
| **`reactor_plc`** | • **Fusion Reactor Logic Adapter**<br>• *(Optional)* `redstone_relay` for physical E-STOP fuel cut | Attach to the **Logic Adapter** (not the Controller or Frame). |
| **`laser_plc`** | • **Final (3rd) Laser Amplifier** | Connect **only the last Laser Amplifier** that fires into the reactor (monitors charge until **≥ 400 MFE** and pulses the beam). |
| **`laser_cubes_plc`** | • **Energy Cubes** feeding your 9 Laser Emitters | Auto-discovers all `*EnergyCube` blocks on its cable. Holds them OFF until you press **PREP LASER**, and auto-stops them at 400 MFE. |
| **`facility_rtu`** *(1 or more!)* | • **Turbine Valve(s)** (Industrial Turbine)<br>• **Induction Port** (Induction Matrix)<br>• **Chemical Tanks** (Deuterium & Tritium)<br>• **Electrolytic Separators** (Deuterium prod)<br>• **Solar Neutron Activators** (Tritium prod)<br>• *(Optional)* **Boiler Valve** (if using a Boiler) | **Deploy as many `facility_rtu` computers as you need** across different locations (e.g., one at Power, one at Deuterium/Tanks, one at your remote Solar Neutron Activators). Each auto-discovers its attached blocks and the Control Center automatically merges all of them! |

> **Wired Modem Reminder:** Right-click every wired modem on a block until its **red ring lights up** so the computer can see it.

### Control Center Computers (4)

Each Control Center computer only needs a **Wireless/Ender Modem** and its **Advanced Monitor** attached:

| Computer / Role | Monitor Size | Purpose |
| :--- | :--- | :--- |
| **`ui_reactor`** | **`2x2`** | Start/Stop, **PREP LASER → START REACTOR**, Injection Rate (`-10/-2/+2/+10`), `MANUAL`/`AUTO` mode, temps & core fuel buffers. |
| **`ui_power`** | **`3x1` horizontal** | Left-to-right power flow: **Reactor Steam** *(or Boiler if connected)* **→ Turbine** (with Dump Mode buttons) **→ Induction Matrix** (charge %, net FE/t, ETA). |
| **`ui_fuel`** | **`3x1` horizontal** | **Deuterium** storage + Electrolytic Separators on the left; **Tritium** storage + Solar Neutron Activators + runtime ETA on the right. |
| **`ui_overview`** | **`2x2`** | Facility-wide KPIs, 12-tile **SCADA Annunciator Panel**, global mode toggle, and 2-tap guarded **MASTER E-STOP**. |

---

## In-Game Installation

Run this single command on **any** of your computers to open the interactive **Terminal GUI Installer**:

```sh
wget run https://raw.githubusercontent.com/kamrantekkit/meka-fusion-control/master/tools/install.lua
```

- Use **Up/Down + Enter** (or mouse click) to select the computer's role (`reactor_plc`, `laser_plc`, `laser_cubes_plc`, `facility_rtu`, `ui_reactor`, `ui_power`, `ui_fuel`, `ui_overview`, or `probe`).
- Press **`[S]`** in the installer to set, change, or clear the shared network secret (`.net_secret.json`) — use the **same secret** on all computers!
- After first install:
  - Run **`update`** to pull the latest files for that computer's role.
  - Run **`update --gui`** to reopen the GUI anytime to switch roles or change the network secret.

*(Prefer non-interactive CLI? Pass the role directly: `wget run .../tools/install.lua reactor_plc --key mysecret`)*

---

## Quick Operating Flow

1. Load a filled **Hohlraum** into the Fusion Reactor.
2. On **`ui_reactor`**, tap **`[ PREP LASER ]`** — `laser_cubes_plc` turns the Energy Cubes ON to charge the 9 emitters → final Laser Amplifier.
3. Once the final amplifier reaches **400 MFE**, `laser_cubes_plc` automatically turns the Energy Cubes OFF and **`[ START REACTOR ]`** appears on `ui_reactor`.
4. Tap **`[ START REACTOR ]`** — `reactor_plc` sets startup injection rate (`2 mB/t`), commands `laser_plc` to fire the beam, and verifies ignition.

---

## Local Testing (CraftOS-PC)

Run the full automated unit & UI test suite locally:
```powershell
powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"
```
