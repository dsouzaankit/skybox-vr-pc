# skybox-vr-pc

PowerShell helpers for the SKYBOX VR (AirScreen) PC client. Four parts: **config**, **start/stop process**, **map path**, **unmap path**.

Defaults live in `skybox_vr_pc.config.json`. Only that share is added or removed; `3d_fullsbs_trans` and other Add-folders entries are left alone. SKYBOX is not quit by the launcher or by `Unmap-SkyboxVrPcShare`.

Requires PowerShell 5.1+. Local client API: `http://127.0.0.1:8018`. Optional exe override: `SKYBOX_VR_PC_EXE` or `3D_PLAYLIST_SKYBOX_EXE`.

## Config

```json
{
  "ShareName": "p_cld_media",
  "SharePath": "P:\\p_cld_media"
}
```

CLI flags override the file: `-ConfigPath`, `-SharePath`, `-ShareName` on the launcher, or the same parameters on `Initialize-SkyboxVrPcConfig` / `Map-SkyboxVrPcShare` / `Unmap-SkyboxVrPcShare`.

## Direct run

```powershell
.\Start-SkyboxPCldMediaShare.ps1
```

Same sequence as a caller that owns teardown: start SKYBOX if idle, map the configured folder, wait for Enter or Ctrl+C, then unmap. SKYBOX stays running.

Killing the console from Task Manager can skip unmap. Run `Unmap-SkyboxVrPcShare` (or this launcher again) to clean up.

## Library parts

Dot-source from other scripts. Callers must start SKYBOX **before** map, and unmap in **their** `finally`.

| File | Role |
| --- | --- |
| `skybox_vr_pc.config.json` | Share name and path |
| `SkyboxVrPc.Config.ps1` | `Initialize-SkyboxVrPcConfig`, `Get-SkyboxVrPcShareTarget` |
| `SkyboxVrPc.Process.ps1` | `Start-SkyboxVrPcProcess`, `Stop-SkyboxVrPcProcess` |
| `SkyboxVrPc.MapPath.ps1` | `Map-SkyboxVrPcShare` (does not start SKYBOX) |
| `SkyboxVrPc.UnmapPath.ps1` | `Unmap-SkyboxVrPcShare` (does not quit SKYBOX) |

`SkyboxVrPc.UnmapPath.ps1` pulls in Config, Process, and MapPath.

```powershell
. .\SkyboxVrPc.UnmapPath.ps1
try {
    if (-not (Start-SkyboxVrPcProcess)) { throw 'Skybox API not reachable' }
    if (-not (Map-SkyboxVrPcShare)) { throw 'Could not map AirScreen share' }
    # ... work ...
} finally {
    [void](Unmap-SkyboxVrPcShare)
}
```

## Process start / stop

`Start-SkyboxVrPcProcess` starts SKYBOX if it is not running (installed exe, else Steam app `1162750`), hides the main window to the tray, and waits until `:8018` answers. Returns `$true` when the API is reachable.

`Stop-SkyboxVrPcProcess` is optional. `-OnlyIfThisSessionStarted` quits SKYBOX only when this session launched it (marker under `%LOCALAPPDATA%\Skybox_vr_pc\`). That marker is separate from the `3d_playlist_local` workflow marker.
