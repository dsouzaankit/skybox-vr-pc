#Requires -Version 5.1
<#
.SYNOPSIS
  Start or stop the SKYBOX VR (AirScreen) PC client. Does not map or unmap folders.

.NOTES
  Dot-source only. Call Start-SkyboxVrPcProcess before Map-SkyboxVrPcShare.
  Stop-SkyboxVrPcProcess is optional; the standalone launcher leaves Skybox running.
#>
$v = Get-Variable -Name SkyboxVrPcProcessDotSourced -Scope Script -ErrorAction SilentlyContinue
if ($null -ne $v -and $v.Value) { return }
$script:SkyboxVrPcProcessDotSourced = $true

. (Join-Path $PSScriptRoot 'SkyboxVrPc.Config.ps1')

function Invoke-SkyboxBackendJson {
    param(
        [Parameter(Mandatory = $true)][string] $Path,
        [ValidateSet('GET', 'POST', 'DELETE')][string] $Method = 'GET',
        $Body = $null,
        [int] $TimeoutSec = 3
    )
    $uri = ($script:SkyboxBackendBaseUrl.TrimEnd('/') + $Path)
    $params = @{
        Uri             = $uri
        Method          = $Method
        UseBasicParsing = $true
        TimeoutSec      = $TimeoutSec
    }
    if ($Method -in @('POST', 'DELETE')) {
        $params.ContentType = 'application/json; charset=utf-8'
        $params.Body = if ($null -eq $Body) { '{}' } elseif ($Body -is [string]) { $Body } else { ($Body | ConvertTo-Json -Compress -Depth 6) }
    }
    $resp = Invoke-WebRequest @params
    if ([string]::IsNullOrWhiteSpace($resp.Content)) { return $null }
    $raw = [string]$resp.Content
    if ($raw.Trim() -eq 'null') { return $null }
    return ($raw | ConvertFrom-Json)
}

function Test-SkyboxBackendReachable {
    try {
        $pong = Invoke-SkyboxBackendJson -Path '/ping' -Method GET
        if ($pong -eq 'pong') { return $true }
        if ([string]$pong -match 'pong') { return $true }
        return $true
    } catch {
        return $false
    }
}

function Wait-SkyboxBackendReachable {
    param([int] $TimeoutSec = 30)
    $deadline = [datetime]::UtcNow.AddSeconds([Math]::Max(1, $TimeoutSec))
    while ([datetime]::UtcNow -lt $deadline) {
        if (Test-SkyboxBackendReachable) { return $true }
        Start-Sleep -Milliseconds 400
    }
    return (Test-SkyboxBackendReachable)
}

function Get-SkyboxSteamLibraryRoots {
    $roots = [System.Collections.Generic.List[string]]::new()
    $steam = $null
    try {
        $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue).InstallPath
    } catch { }
    if ([string]::IsNullOrWhiteSpace($steam)) {
        foreach ($c in @(
                (Join-Path ${env:ProgramFiles(x86)} 'Steam')
                (Join-Path $env:ProgramFiles 'Steam')
            )) {
            if ($c -and (Test-Path -LiteralPath $c)) { $steam = $c; break }
        }
    }
    if ([string]::IsNullOrWhiteSpace($steam) -or -not (Test-Path -LiteralPath $steam)) {
        return @()
    }
    [void]$roots.Add($steam)
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        $text = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
        if ($text) {
            foreach ($m in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
                $p = ($m.Groups[1].Value -replace '\\\\', '\').Trim()
                if ($p -and (Test-Path -LiteralPath $p) -and -not ($roots -contains $p)) {
                    [void]$roots.Add($p)
                }
            }
        }
    }
    return @($roots.ToArray())
}

function Test-SkyboxSteamAppInstalled {
    $acf = "appmanifest_$($script:SkyboxSteamAppId).acf"
    foreach ($root in (Get-SkyboxSteamLibraryRoots)) {
        $p = Join-Path $root "steamapps\$acf"
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $true }
    }
    return $false
}

function ConvertFrom-SkyboxShortcutTarget {
    param([Parameter(Mandatory = $true)][string] $LnkPath)
    try {
        $sh = New-Object -ComObject WScript.Shell
        $tgt = [string]$sh.CreateShortcut($LnkPath).TargetPath
        if ($tgt -and (Test-Path -LiteralPath $tgt -PathType Leaf)) { return $tgt }
    } catch { }
    return $null
}

function Get-SkyboxPcClientPath {
    $envPath = [string]$env:SKYBOX_VR_PC_EXE
    if ([string]::IsNullOrWhiteSpace($envPath)) {
        $envPath = [string]$env:3D_PLAYLIST_SKYBOX_EXE
    }
    if (-not [string]::IsNullOrWhiteSpace($envPath) -and (Test-Path -LiteralPath $envPath.Trim() -PathType Leaf)) {
        return [System.IO.Path]::GetFullPath($envPath.Trim())
    }
    $exeNames = @('SKYBOX.exe', 'Skybox.exe', 'SkyboxVR.exe', 'SkyboxDesktop.exe')
    $dirHints = @(
        (Join-Path $env:ProgramFiles 'SKYBOX VR Video Player')
        (Join-Path $env:ProgramFiles 'SKYBOX')
        (Join-Path ${env:ProgramFiles(x86)} 'SKYBOX VR Video Player')
        (Join-Path ${env:ProgramFiles(x86)} 'SKYBOX')
        (Join-Path $env:LOCALAPPDATA 'SKYBOX VR Video Player')
        (Join-Path $env:LOCALAPPDATA 'Programs\SKYBOX VR Video Player')
        (Join-Path $env:LOCALAPPDATA 'Programs\SKYBOX')
        (Join-Path $env:LOCALAPPDATA 'SKYBOX')
    )
    foreach ($root in (Get-SkyboxSteamLibraryRoots)) {
        $dirHints += (Join-Path $root 'steamapps\common\SKYBOX VR Video Player')
        $dirHints += (Join-Path $root 'steamapps\common\SKYBOX')
    }
    foreach ($dir in $dirHints) {
        if ([string]::IsNullOrWhiteSpace($dir) -or -not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($name in $exeNames) {
            $p = Join-Path $dir $name
            if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
        }
    }
    foreach ($menu in @(
            (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs')
            (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs')
        )) {
        if (-not (Test-Path -LiteralPath $menu)) { continue }
        $lnk = Get-ChildItem -LiteralPath $menu -Filter '*SKYBOX*.lnk' -Recurse -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($lnk) {
            $tgt = ConvertFrom-SkyboxShortcutTarget -LnkPath $lnk.FullName
            if ($tgt) { return $tgt }
        }
    }
    foreach ($rootKey in @(
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
            'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )) {
        $hit = Get-ItemProperty $rootKey -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match '(?i)skybox' } |
            Select-Object -First 1
        if (-not $hit) { continue }
        $icon = [string]$hit.DisplayIcon
        if ($icon -match '^"?([^"]+\.exe)') {
            $p = $Matches[1]
            if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
        }
        $loc = [string]$hit.InstallLocation
        if ($loc -and (Test-Path -LiteralPath $loc)) {
            foreach ($name in $exeNames) {
                $p = Join-Path $loc $name
                if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
            }
        }
    }
    return $null
}

function Test-SkyboxPcClientRunning {
    foreach ($n in $script:SkyboxProcessNames) {
        if (@(Get-Process -Name $n -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    }
    return $false
}

function Get-SkyboxPcClientPids {
    $ids = [System.Collections.Generic.List[uint32]]::new()
    foreach ($n in $script:SkyboxProcessNames) {
        foreach ($p in @(Get-Process -Name $n -ErrorAction SilentlyContinue)) {
            if ($p.Id -gt 0) { [void]$ids.Add([uint32]$p.Id) }
        }
    }
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
                $_.MainWindowTitle -and ($_.MainWindowTitle -match '(?i)skybox')
            })) {
        if ($p.Id -gt 0 -and -not ($ids -contains [uint32]$p.Id)) {
            [void]$ids.Add([uint32]$p.Id)
        }
    }
    return @($ids.ToArray())
}

function Get-SkyboxPcClientWinCSharp {
    @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class SkyboxVrPcWin {
    public const int SW_HIDE = 0;
    public const int GWL_EXSTYLE = -20;
    public const int WS_EX_TOOLWINDOW = 0x00000080;
    public const int WS_EX_NOACTIVATE = 0x08000000;
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lp, int n);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder lp, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hWnd, uint cmd);
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    public const uint GW_OWNER = 4;
    static string Title(IntPtr h) {
        var sb = new StringBuilder(512);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }
    static string Cls(IntPtr h) {
        var sb = new StringBuilder(256);
        GetClassName(h, sb, sb.Capacity);
        return sb.ToString();
    }
    static bool IsMainSkyboxWindow(IntPtr h) {
        return Title(h).IndexOf("SKYBOX", StringComparison.OrdinalIgnoreCase) >= 0;
    }
    static bool IsHelperWindow(IntPtr h) {
        if (IsMainSkyboxWindow(h)) return false;
        string c = Cls(h);
        if (c.Equals("IME", StringComparison.OrdinalIgnoreCase)) return true;
        if (c.Equals("MSCTFIME UI", StringComparison.OrdinalIgnoreCase)) return true;
        if (c.Equals("Electron_NotifyIconHostWindow", StringComparison.OrdinalIgnoreCase)) return true;
        if (c.Equals("Chrome_SystemMessageWindow", StringComparison.OrdinalIgnoreCase)) return true;
        if (c.Equals("Base_PowerMessageWindow", StringComparison.OrdinalIgnoreCase)) return true;
        if (c.StartsWith("Chrome_WidgetWin_", StringComparison.OrdinalIgnoreCase) && string.IsNullOrWhiteSpace(Title(h))) return true;
        int ex = GetWindowLong(h, GWL_EXSTYLE);
        if ((ex & WS_EX_TOOLWINDOW) != 0) return true;
        if ((ex & WS_EX_NOACTIVATE) != 0) return true;
        if (GetWindow(h, GW_OWNER) != IntPtr.Zero) return true;
        if (string.IsNullOrWhiteSpace(Title(h))) return true;
        return false;
    }
    public static int MinimizePids(uint[] pids) {
        if (pids == null || pids.Length == 0) return 0;
        var set = new HashSet<uint>(pids);
        int n = 0;
        EnumWindows((h, l) => {
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            if (!set.Contains(pid)) return true;
            if (IsHelperWindow(h)) {
                if (IsWindowVisible(h)) ShowWindow(h, SW_HIDE);
                return true;
            }
            if (!IsMainSkyboxWindow(h)) return true;
            if (!IsWindowVisible(h)) return true;
            ShowWindow(h, SW_HIDE);
            n++;
            return true;
        }, IntPtr.Zero);
        return n;
    }
    public static bool IsMainWindowVisible(uint[] pids) {
        if (pids == null || pids.Length == 0) return false;
        var set = new HashSet<uint>(pids);
        bool seen = false;
        EnumWindows((h, l) => {
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            if (!set.Contains(pid)) return true;
            if (!IsMainSkyboxWindow(h)) return true;
            if (IsWindowVisible(h)) { seen = true; return false; }
            return true;
        }, IntPtr.Zero);
        return seen;
    }
}
'@
}

function Initialize-SkyboxPcClientNative {
    if ('SkyboxVrPcWin' -as [type]) { return }
    Add-Type -TypeDefinition (Get-SkyboxPcClientWinCSharp)
}

function Minimize-SkyboxPcClientWindows {
    try { Initialize-SkyboxPcClientNative } catch { return 0 }
    $pids = @(Get-SkyboxPcClientPids)
    if ($pids.Count -eq 0) { return 0 }
    try {
        return [int][SkyboxVrPcWin]::MinimizePids($pids)
    } catch {
        return 0
    }
}

function Start-SkyboxPcClientMinimizeWatch {
    param([int] $Seconds = 30)
    $names = @($script:SkyboxProcessNames)
    $csharp = Get-SkyboxPcClientWinCSharp
    Get-Job -Name 'SkyboxVrPcMinimize' -ErrorAction SilentlyContinue |
        Stop-Job -PassThru -ErrorAction SilentlyContinue |
        Remove-Job -Force -ErrorAction SilentlyContinue | Out-Null
    $block = {
        param([string[]] $ProcNames, [int] $Sec, [string] $TypeDef)
        if (-not ('SkyboxVrPcWin' -as [type])) {
            Add-Type -TypeDefinition $TypeDef
        }
        $deadline = [datetime]::UtcNow.AddSeconds([Math]::Max(3, $Sec))
        $everHidden = $false
        $hiddenStableUtc = [datetime]::MinValue
        while ([datetime]::UtcNow -lt $deadline) {
            $ids = New-Object System.Collections.Generic.List[uint32]
            foreach ($n in $ProcNames) {
                foreach ($p in @(Get-Process -Name $n -ErrorAction SilentlyContinue)) {
                    [void]$ids.Add([uint32]$p.Id)
                }
            }
            foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
                        $_.MainWindowTitle -and ($_.MainWindowTitle -match '(?i)skybox')
                    })) {
                [void]$ids.Add([uint32]$p.Id)
            }
            $idArr = @($ids.ToArray())
            $visible = ($idArr.Count -gt 0) -and [SkyboxVrPcWin]::IsMainWindowVisible($idArr)
            if ($visible) {
                if ($everHidden -and $hiddenStableUtc -ne [datetime]::MinValue -and
                    ([datetime]::UtcNow - $hiddenStableUtc).TotalSeconds -ge 1.2) {
                    break
                }
                [void][SkyboxVrPcWin]::MinimizePids($idArr)
                $everHidden = $true
                $hiddenStableUtc = [datetime]::MinValue
            } elseif ($everHidden) {
                if ($hiddenStableUtc -eq [datetime]::MinValue) {
                    $hiddenStableUtc = [datetime]::UtcNow
                }
                if (([datetime]::UtcNow - $hiddenStableUtc).TotalSeconds -ge 1.5) {
                    break
                }
            }
            Start-Sleep -Milliseconds 700
        }
    }
    try {
        if (Get-Command Start-ThreadJob -ErrorAction SilentlyContinue) {
            [void](Start-ThreadJob -Name 'SkyboxVrPcMinimize' -ScriptBlock $block -ArgumentList @(, $names), $Seconds, $csharp)
        } else {
            [void](Start-Job -Name 'SkyboxVrPcMinimize' -ScriptBlock $block -ArgumentList @(, $names), $Seconds, $csharp)
        }
    } catch { }
}

function Stop-SkyboxPcClientMinimizeWatch {
    Get-Job -Name 'SkyboxVrPcMinimize' -ErrorAction SilentlyContinue |
        Stop-Job -PassThru -ErrorAction SilentlyContinue |
        Remove-Job -Force -ErrorAction SilentlyContinue | Out-Null
}

function Start-SkyboxPcClientDetached {
    param(
        [Parameter(Mandatory = $true)][string] $FilePath,
        [string] $Arguments = ''
    )
    if ($FilePath -notmatch '(?i)^steam:' -and [string]::IsNullOrWhiteSpace($Arguments) -and (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        $cmdArgs = '/c start "" "' + $FilePath + '"'
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "$env:SystemRoot\System32\cmd.exe"
        $psi.Arguments = $cmdArgs
        $psi.UseShellExecute = $true
        $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        [void][System.Diagnostics.Process]::Start($psi)
        return
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    if (-not [string]::IsNullOrWhiteSpace($Arguments)) {
        $psi.Arguments = $Arguments
    }
    $psi.UseShellExecute = $true
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    [void][System.Diagnostics.Process]::Start($psi)
}

function Get-SkyboxVrPcStartedMarkerPath {
    Join-Path $env:LOCALAPPDATA 'Skybox_vr_pc\skybox-started-by-session.marker'
}

function Set-SkyboxVrPcStartedMarker {
    $p = Get-SkyboxVrPcStartedMarkerPath
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
    Set-Content -LiteralPath $p -Value (Get-Date -Format o) -Encoding ascii
}

function Clear-SkyboxVrPcStartedMarker {
    $p = Get-SkyboxVrPcStartedMarkerPath
    if (Test-Path -LiteralPath $p) {
        Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    }
}

function Test-SkyboxVrPcStartedByThisSession {
    Test-Path -LiteralPath (Get-SkyboxVrPcStartedMarkerPath)
}

function Start-SkyboxVrPcProcess {
    <#
      Start SKYBOX VR desktop if idle, hide to tray, wait for http://127.0.0.1:8018.
      Returns $true when the local API is reachable.
    #>
    $already = Test-SkyboxPcClientRunning
    if ($already) {
        try { Clear-SkyboxVrPcStartedMarker } catch { }
        $path = Get-SkyboxPcClientPath
        Write-Host ("[skybox] Already running{0}" -f $(if ($path) { ": $path" } else { '' }))
        $winDeadline = [datetime]::UtcNow.AddSeconds(3)
        while ([datetime]::UtcNow -lt $winDeadline) {
            if ((Minimize-SkyboxPcClientWindows) -gt 0) { break }
            Start-Sleep -Milliseconds 400
        }
        Start-SkyboxPcClientMinimizeWatch -Seconds 20
        if (Wait-SkyboxBackendReachable -TimeoutSec 12) { return $true }
        Write-Warning '[skybox] Process is running but http://127.0.0.1:8018 is not ready yet.'
        return $false
    }

    $path = Get-SkyboxPcClientPath
    if ($path) {
        Write-Host "[skybox] Starting SKYBOX VR desktop (hide to tray): $path"
        try {
            Start-SkyboxPcClientDetached -FilePath $path
        } catch {
            Write-Warning ("[skybox] Start failed: {0}" -f $_.Exception.Message)
            return $false
        }
    } elseif (Test-SkyboxSteamAppInstalled) {
        $uri = "steam://rungameid/$($script:SkyboxSteamAppId)"
        Write-Host "[skybox] SKYBOX.exe not on disk; starting installed Steam app (hide to tray) $uri"
        try {
            Start-SkyboxPcClientDetached -FilePath $uri
        } catch {
            Write-Warning ("[skybox] Steam start failed: {0}" -f $_.Exception.Message)
            return $false
        }
    } else {
        Write-Warning '[skybox] NOT INSTALLED - cannot start SKYBOX VR desktop. Install SKYBOX VR Video Player or set SKYBOX_VR_PC_EXE / 3D_PLAYLIST_SKYBOX_EXE.'
        return $false
    }

    try { Set-SkyboxVrPcStartedMarker } catch { }

    $procDeadline = [datetime]::UtcNow.AddSeconds(8)
    while ([datetime]::UtcNow -lt $procDeadline) {
        if (Test-SkyboxPcClientRunning) { break }
        Start-Sleep -Milliseconds 400
    }
    if (Test-SkyboxPcClientRunning) {
        Start-SkyboxPcClientMinimizeWatch -Seconds 30
        [void](Minimize-SkyboxPcClientWindows)
    } else {
        Write-Warning '[skybox] Process not seen yet; continuing anyway'
        Start-SkyboxPcClientMinimizeWatch -Seconds 30
    }
    if (Wait-SkyboxBackendReachable -TimeoutSec 30) {
        Write-Host '[skybox] Local API ready (http://127.0.0.1:8018)'
        return $true
    }
    Write-Warning '[skybox] Started (or launch issued) but http://127.0.0.1:8018 is not reachable yet.'
    return $false
}

function Stop-SkyboxVrPcProcess {
    param([switch] $OnlyIfThisSessionStarted)

    Stop-SkyboxPcClientMinimizeWatch
    if ($OnlyIfThisSessionStarted -and -not (Test-SkyboxVrPcStartedByThisSession)) {
        return
    }

    $skip = @{
        'steam'          = $true
        'steamwebhelper' = $true
        'steamservice'   = $true
        'chrome'         = $true
        'msedge'         = $true
        'pwsh'           = $true
        'powershell'     = $true
        'explorer'       = $true
    }
    $ids = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($id in @(Get-SkyboxPcClientPids)) {
        if ($id -le 0) { continue }
        try {
            $proc = Get-Process -Id $id -ErrorAction Stop
            $base = $proc.ProcessName
            if ($base -and $skip.ContainsKey($base.ToLowerInvariant())) { continue }
        } catch {
            continue
        }
        [void]$ids.Add([int]$id)
    }
    try {
        foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
            $exe = [string]$p.ExecutablePath
            if ([string]::IsNullOrWhiteSpace($exe) -or ($exe -notmatch '(?i)skybox')) { continue }
            $base = [System.IO.Path]::GetFileNameWithoutExtension([string]$p.Name)
            if ($base -and $skip.ContainsKey($base.ToLowerInvariant())) { continue }
            if ($p.ProcessId -gt 0) { [void]$ids.Add([int]$p.ProcessId) }
        }
    } catch { }

    if ($ids.Count -eq 0) {
        Clear-SkyboxVrPcStartedMarker
        return
    }

    Write-Host ("[skybox] Quitting SKYBOX VR desktop ({0} process(es))" -f $ids.Count)
    foreach ($id in $ids) {
        try { & taskkill.exe /PID $id /T /F 2>&1 | Out-Null } catch { }
        try { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Milliseconds 400
    foreach ($id in $ids) {
        try { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Clear-SkyboxVrPcStartedMarker
}
