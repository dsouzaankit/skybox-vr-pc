# skybox-vr-pc

PowerShell helpers for the SKYBOX VR (AirScreen) PC client. Four parts: **config**, **start/stop process**, **map path**, **unmap path**.

Defaults live in `skybox_vr_pc.config.json` (`Shares[]`, plus `ShareName` / `SharePath` for the first entry). Only the standalone launcher (`Start-SkyboxPCldMediaShare.ps1`) maps and unmaps every share (`-All`). Importing scripts map the first share only unless they pass `-All`. `Unmap-SkyboxVrPcShare` does not quit SKYBOX. The standalone launcher unmaps, then quits SKYBOX only if this run started it.

Requires PowerShell 5.1+. Local client API: `http://127.0.0.1:8018`. Optional exe override: `SKYBOX_VR_PC_EXE` or `3D_PLAYLIST_SKYBOX_EXE`.

## Config

```json
{
  "ShareName": "p_cld_media",
  "SharePath": "P:\\p_cld_media",
  "Shares": [
    { "ShareName": "p_cld_media", "SharePath": "P:\\p_cld_media" },
    { "ShareName": "3d_fullsbs_trans", "SharePath": "M:\\m1_media\\3d_fullsbs_trans" }
  ]
}
```

Phone media for Quest is **not** an AirScreen Add-folders share of the rclone `L:` mount (unreliable). Add the phone to SKYBOX on the Quest as a WebDAV server instead (**SKYBOX Push** on the `ios_3d_loop_segments` Quest control page).

CLI flags override the file: `-ConfigPath`, `-SharePath`, `-ShareName` on the launcher, or the same parameters on `Initialize-SkyboxVrPcConfig` / `Map-SkyboxVrPcShare` / `Unmap-SkyboxVrPcShare`.

## Direct run

```powershell
.\Start-SkyboxPCldMediaShare.ps1
```

Starts SKYBOX if idle, hides it to the tray, maps **every** `Shares[]` path (`p_cld_media`, `3d_fullsbs_trans`), then **keeps this console open** until Enter or Ctrl+C. Missing folders are still sent to Add-folders. If this run started SKYBOX, it is quit after unmap. If SKYBOX was already running, it is left alone.

An Explorer shortcut (or double-click) to the `.ps1` often uses a host that cannot wait, so the first window closes. The script then starts a normal `powershell.exe -File … -Hosted` window that stays up. Running from an already-open PowerShell prompt does not relaunch.

Killing the console from Task Manager can skip unmap and quit. Run `Unmap-SkyboxVrPcShare` (or this launcher again) to clean up.

## Library parts

Dot-source from other scripts. Callers must start SKYBOX **before** map, and unmap in **their** `finally`. Omit `-All` so only the first config share is mapped (`p_cld_media`). `-All` is for the standalone launcher.

| File | Role |
| --- | --- |
| `skybox_vr_pc.config.json` | Share list (`Shares[]`) |
| `SkyboxVrPc.Config.ps1` | `Initialize-SkyboxVrPcConfig`, `Get-SkyboxVrPcShareTarget`, `Get-SkyboxVrPcShareTargets` |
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
    Stop-SkyboxVrPcProcess -OnlyIfThisSessionStarted
}
```

## Process start / stop

`Start-SkyboxVrPcProcess` starts SKYBOX if it is not running (installed exe, else Steam app `1162750`), hides the main window to the tray (20s watch if already running, 30s if this session started it; stops once the window stays hidden ~1.5s), and waits until `:8018` answers. Returns `$true` when the API is reachable.

`Stop-SkyboxVrPcProcess` is optional for importers. `-OnlyIfThisSessionStarted` quits SKYBOX only when this session launched it (marker under `%LOCALAPPDATA%\Skybox_vr_pc\`). The standalone launcher always uses this flag.

## Downstream repos (submodule bump)

Pushing here does **not** move other repos. Any git tree that vendors this project as `Skybox_vr_pc` still points at the old SHA until you bump and commit the pointer.

| Repo | Path | After an update here |
| --- | --- | --- |
| [3d_loop_segments](https://github.com/dsouzaankit/3d_loop_segments) | `Skybox_vr_pc/` | Bump submodule, commit, push |

No longer consumers (2026-12-18): `3d_playlist_local`, `global_rand_3d_playlist` and `ios_3d_loop_segments` stopped using the SKYBOX PC client and dropped this submodule. Playlist copies deployed to media folders before that still use it until redeployed.

`3d_loop_segments` also falls back to `SKYBOX_VR_PC_ROOT` or `P:\all_scripts\Skybox_vr_pc` if the submodule tree is missing. Deploy copies still ship whatever SHA was recorded at bump time.

```powershell
git submodule update --remote Skybox_vr_pc
git add Skybox_vr_pc
git commit -m "Bump Skybox_vr_pc submodule."
git push
```
