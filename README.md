# {{PROJECT_NAME}} (CC: Tweaked 1.21)

Reusable multi-computer **CC: Tweaked (Minecraft 1.21)** project template featuring:

- **Shared `common/` Core:** Versioned protocol skeleton, JSON config with recursive default merging, `rednet` networking with heartbeat `Watchdog` + pure Lua 5.2 keyed packet signing & replay protection, and dark-mode C2/industrial UI helpers (`ui_util.lua`).
- **GitHub Fleet Installer (`tools/install.lua` + `manifest.json`):** One-command per-role install, auto-`startup.lua`, masked `.net_secret.json` network password prompt, and self-updating `update` command.
- **Stage 0 Hardware Probe (`tools/probe.lua`):** Scans local + wired-modem peripherals (including Mekanism, Create, Advanced Peripherals, and inventories) and dumps exact methods & read-only samples to `probe_dump.json`.
- **CraftOS-PC Headless Test Harness (`sim/` + `tools/test.ps1`):** Local Lua 5.2 unit/integration testing and mock monitor rendering without launching Minecraft.

---

## Starting a New Project From This Template

1. Copy this folder (or click **"Use this template"** on GitHub).
2. Update `DEFAULT_REPO` and `DEFAULT_BRANCH` in `tools/install.lua`.
3. Update `PROTOCOL` in `common/protocol.lua` (e.g., `"mek_fusion_v1"`).
4. Fill in `AGENTS.md`, `docs/PLAN.md`, and `docs/CONTEXT.md` for your project.
5. Push to GitHub and run the Stage 0 probe in-game:
   ```sh
   wget run https://raw.githubusercontent.com/<USER>/<REPO>/main/tools/install.lua probe
   probe
   ```
6. Run local tests anytime in CraftOS-PC:
   ```powershell
   powershell -ExecutionPolicy Bypass -File ".\tools\test.ps1"
   ```

## Installing Roles In-Game

```sh
wget run https://raw.githubusercontent.com/<USER>/<REPO>/main/tools/install.lua <role>
```

Starter roles in `manifest.json`: `probe`, `controller`, `monitor`. After first install, run `update` on any computer to pull the latest version.
