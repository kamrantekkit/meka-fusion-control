# Mekanism 1.21 Verified CC: Tweaked Peripheral APIs

Captured in-game via [tools/probe.lua](../../tools/probe.lua) (`tools/probe_dump.json`).

> **Energy Unit Note:** Mekanism reports all energy values in **Joules (J)** where `1 FE = 2.5 J` by default (`400 MFE = 1,000,000,000 J = 1 GJ`).

---

## 1. Fusion Reactor Logic Adapter (`fusionReactorLogicAdapter`)
- **Verified Type:** `"fusionReactorLogicAdapter"`
- **Key Getters:**
  - `isFormed()` → `boolean`
  - `isIgnited()` → `boolean`
  - `getPlasmaTemperature()` → `number` (Kelvin)
  - `getCaseTemperature()` → `number` (Kelvin)
  - `getIgnitionTemperature(activeCooled)` → `number` (`~100,000,001 K`)
  - `getInjectionRate()` → `number` (even `0..98`)
  - `getMinInjectionRate(activeCooled)` → `number` (`2`)
  - `getProductionRate()` → `number` (J/t)
  - `getPassiveGeneration(activeCooled)` → `number` (J/t)
  - `getHohlraum()` → `{ name = "minecraft:air", count = 0 }` (when loaded: `count > 0` and `name ~= "minecraft:air"`)
  - `getDeuterium()`, `getTritium()`, `getDTFuel()` → `{ name = "mekanism:empty", amount = 0 }`
  - `getDeuteriumCapacity()`, `getTritiumCapacity()`, `getDTFuelCapacity()` → `1000`
  - `getWater()`, `getSteam()` → `{ name = "minecraft:empty" | "mekanism:empty", amount = 0 }`
  - **Air-Cooled Gotcha:** When heat is extracted via Thermodynamic Conductors to a Boiler (not water-cooled inside the reactor), `getWaterCapacity()` and `getSteamCapacity()` return `0`, causing `getWaterFilledPercentage()` and `getSteamFilledPercentage()` to return **`nan`**. Always guard against `capacity == 0` / `nan`.
- **Key Setters:**
  - `setInjectionRate(rate)` — sets even injection rate (`0..98`).
  - `setActiveCooledLogic(bool)`, `setLogicMode(mode)`.

---

## 2. Laser Amplifier (`laserAmplifier`)
- **Verified Type:** `"laserAmplifier"`
- **Key Getters:**
  - `getEnergy()` → `number` (Joules; `READY` at `>= 1,000,000,000 J` = `400 MFE`)
  - `getMaxEnergy()` → `5,000,000,000` J (`2 GFE`)
  - `getEnergyFilledPercentage()` → `0..1`
  - `getMinThreshold()` / `getMaxThreshold()` → Joules
  - `getRedstoneMode()` → `"DISABLED"` | `"HIGH"` | `"LOW"` | `"PULSE"`
  - `getRedstoneOutputMode()` → string
- **Key Setters (Direct Software Firing!):**
  - `setRedstoneMode(mode)` — Hold charge with `"HIGH"` (assuming no redstone signal) and fire directly by switching to `"DISABLED"` briefly, then back to `"HIGH"`.
  - `setMinThreshold(joules)` / `setMaxThreshold(joules)` / `setDelay(ticks)` / `setRedstoneOutputMode(mode)`.
  - *(Optional fallback: pulse an attached `redstone_relay` while amplifier is in `"HIGH"` mode.)*

---

## 3. Thermoelectric Boiler Valve (`boilerValve`)
- **Verified Type:** `"boilerValve"`
- **Key Getters:**
  - `isFormed()` → `boolean`
  - `getTemperature()` → `number` (Kelvin)
  - `getBoilRate()` / `getMaxBoilRate()` / `getBoilCapacity()` → `number` (mB/t)
  - `getWater()` → `{ name, amount }`, `getWaterCapacity()`, `getWaterFilledPercentage()`
  - `getSteam()` → `{ name, amount }`, `getSteamCapacity()`, `getSteamFilledPercentage()`

---

## 4. Industrial Turbine Valve (`turbineValve`)
- **Verified Type:** `"turbineValve"`
- **Key Getters:**
  - `isFormed()` → `boolean`
  - `getProductionRate()` / `getMaxProduction()` → `number` (J/t)
  - `getFlowRate()` / `getMaxFlowRate()` / `getLastSteamInputRate()` → `number` (mB/t)
  - `getSteam()` → `{ name, amount }`, `getSteamCapacity()`, `getSteamFilledPercentage()`
  - `getEnergy()` / `getMaxEnergy()` / `getEnergyFilledPercentage()`
  - `getDumpingMode()` → `"IDLE"` | `"DUMPING_EXCESS"` | `"DUMPING"`
- **Key Setters:**
  - `setDumpingMode(mode)` / `incrementDumpingMode()` / `decrementDumpingMode()`.

---

## 5. Induction Matrix Port (`inductionPort`)
- **Verified Type:** `"inductionPort"`
- **Key Getters:**
  - `isFormed()` → `boolean`
  - `getEnergy()` / `getMaxEnergy()` / `getEnergyFilledPercentage()`
  - `getLastInput()` / `getLastOutput()` / `getTransferCap()` → `number` (J/t)
  - `getInstalledCells()` / `getInstalledProviders()`

---

## 6. Chemical Tanks (`*ChemicalTank`, e.g. `ultimateChemicalTank`)
- **Verified Type:** `"ultimateChemicalTank"` *(tier-prefixed! Match any type ending with `"ChemicalTank"`)*
- **Key Getters:**
  - `getStored()` → `{ name = "mekanismgenerators:deuterium" | "mekanismgenerators:tritium" | "mekanismgenerators:fusion_fuel", amount = number }`
  - `getCapacity()` → `8,192,000` (Ultimate tier)
  - `getFilledPercentage()` → `0..1`
  - `getDumpingMode()` → `"IDLE"` | `"DUMPING_EXCESS"` | `"DUMPING"`

---

## 7. Fuel Production Machines
- **Electrolytic Separator (`electrolyticSeparator`):**
  - `getInput()` → `{ name = "mekanism:heavy_water", amount }`
  - `getLeftOutput()` → `{ name = "mekanismgenerators:deuterium", amount }`
  - `getRightOutput()` → `{ name = "mekanism:oxygen", amount }`
  - `getEnergy()`, `getMaxEnergy()`, `getEnergyFilledPercentage()`, `getEnergyUsage()`, `getRedstoneMode()`
- **Solar Neutron Activator (`solarNeutronActivator`):**
  - `getInput()` → `{ name = "mekanism:lithium", amount }`
  - `getOutput()`, `getOutputCapacity()`, `getOutputFilledPercentage()`
  - `getProductionRate()`, `getPeakProductionRate()`, `canSeeSun()`, `getRedstoneMode()`

---

## 8. Redstone Relay (`redstone_relay`)
- **Verified Type:** `"redstone_relay"`
- **Methods:** `getInput(side)`, `setOutput(side, bool)`, `getOutput(side)`, `getAnalogInput(side)`, `setAnalogOutput(side, level)`.
