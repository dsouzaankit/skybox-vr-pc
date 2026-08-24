#Requires -Version 5.1
<#
.SYNOPSIS
  Start SKYBOX VR if idle, map the configured AirScreen share, wait until you quit,
  then unmap. Quits Skybox only if this launcher started it.

.DESCRIPTION
  Direct-run launcher. Library parts (dot-source these from other scripts):
    SkyboxVrPc.Config.ps1     Initialize-SkyboxVrPcConfig / Get-SkyboxVrPcShareTarget
    SkyboxVrPc.Process.ps1    Start-SkyboxVrPcProcess / Stop-SkyboxVrPcProcess
    SkyboxVrPc.MapPath.ps1    Map-SkyboxVrPcShare
    SkyboxVrPc.UnmapPath.ps1  Unmap-SkyboxVrPcShare

  Importer pattern (teardown belongs to the caller):
    . P:\all_scripts\Skybox_vr_pc\SkyboxVrPc.UnmapPath.ps1  # pulls Config, Process, MapPath
    try {
      if (-not (Start-SkyboxVrPcProcess)) { throw 'Skybox API not reachable' }
      if (-not (Map-SkyboxVrPcShare -All)) { throw 'Could not map AirScreen share' }
      # ... work ...
    } finally {
      [void](Unmap-SkyboxVrPcShare -All)
      Stop-SkyboxVrPcProcess -OnlyIfThisSessionStarted
    }

  ShareName / SharePath / Shares[] from skybox_vr_pc.config.json.
  Standalone map/unmap uses every Shares[] entry (p_cld_media, L:, 3d_fullsbs_trans).

.NOTES
  Ctrl+C and normal console close run finally. Killing the window from Task Manager
  can skip unmap until you run Unmap-SkyboxVrPcShare (or this launcher) again.
#>
param(
    [string] $ConfigPath = '',
    [string] $SharePath = '',
    [string] $ShareName = '',
    [switch] $Hosted
)

$ErrorActionPreference = 'Stop'

function Test-SkyboxVrPcExplorerLaunch {
    try {
        if ([Console]::IsInputRedirected) { return $true }
    } catch {
        return $true
    }
    try {
        $self = Get-CimInstance Win32_Process -Filter "ProcessId=$PID" -ErrorAction Stop
        $parId = [int]$self.ParentProcessId
        for ($i = 0; $i -lt 4 -and $parId -gt 0; $i++) {
            $par = Get-CimInstance Win32_Process -Filter "ProcessId=$parId" -ErrorAction Stop
            $n = [string]$par.Name
            if ($n -match '(?i)^(explorer|sihost)\.exe$') { return $true }
            $parId = [int]$par.ParentProcessId
        }
    } catch { }
    return $false
}

if (-not $Hosted.IsPresent -and (Test-SkyboxVrPcExplorerLaunch)) {
    $file = $PSCommandPath
    if ([string]::IsNullOrWhiteSpace($file)) {
        $file = [string]$MyInvocation.MyCommand.Path
    }
    $pwsh = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path -LiteralPath $pwsh -PathType Leaf)) {
        $pwsh = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    }
    $arg = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $file + '" -Hosted'
    if ($PSBoundParameters.ContainsKey('ConfigPath') -and -not [string]::IsNullOrWhiteSpace($ConfigPath)) {
        $arg += ' -ConfigPath "' + $ConfigPath + '"'
    }
    if ($PSBoundParameters.ContainsKey('SharePath') -and -not [string]::IsNullOrWhiteSpace($SharePath)) {
        $arg += ' -SharePath "' + $SharePath + '"'
    }
    if ($PSBoundParameters.ContainsKey('ShareName') -and -not [string]::IsNullOrWhiteSpace($ShareName)) {
        $arg += ' -ShareName "' + $ShareName + '"'
    }
    $wd = Split-Path -Parent $file
    Start-Process -FilePath $pwsh -ArgumentList $arg -WorkingDirectory $wd
    exit 0
}

. (Join-Path $PSScriptRoot 'SkyboxVrPc.UnmapPath.ps1')

[void](Initialize-SkyboxVrPcConfig -ConfigPath $ConfigPath)
$targets = @(Get-SkyboxVrPcShareTargets)
if ($targets.Count -eq 0) {
    throw 'No AirScreen shares in skybox_vr_pc.config.json.'
}
$primary = $targets[0]
if (-not (Test-SkyboxVrPcShareFolder -ResolvedPath $primary.SharePath)) {
    throw "Share folder not found: $($primary.SharePath)"
}
$shareLabel = (($targets | ForEach-Object { '{0} ({1})' -f $_.ShareName, $_.SharePath }) -join ', ')
$target = $primary
Write-Host ("[skybox] Config has {0} share(s): {1}" -f $targets.Count, $shareLabel)

function Wait-SkyboxVrPcUserExit {
    param([string] $ShareName)
    Write-Host ''
    Write-Host ("AirScreen shares are active. Press Enter or Ctrl+C to unmap {0} and exit." -f $ShareName)
    Write-Host 'SKYBOX is quit on exit only if this script started it.'
    try {
        while ($true) {
            if ([Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                if ($key.Key -eq [ConsoleKey]::Enter) { return }
            }
            Start-Sleep -Milliseconds 250
        }
    } catch {
        while ($true) { Start-Sleep -Seconds 3600 }
    }
}

try {
    [Console]::TreatControlCAsInput = $false
} catch { }

try {
    Write-Host ("Skybox AirScreen shares: {0} (config {1})" -f $shareLabel, $target.ConfigPath)
    $started = Start-SkyboxVrPcProcess
    if (-not $started -and -not (Test-SkyboxBackendReachable)) {
        throw 'SKYBOX VR desktop local API is not reachable; cannot add the AirScreen share.'
    }
    if (-not (Map-SkyboxVrPcShare -All)) {
        throw "Could not add AirScreen share(s) $shareLabel"
    }
    Wait-SkyboxVrPcUserExit -ShareName $shareLabel
} finally {
    Stop-SkyboxPcClientMinimizeWatch
    try {
        [void](Unmap-SkyboxVrPcShare -All)
    } catch {
        Write-Warning ("Skybox PC client mapping cleanup on quit failed: {0}" -f $_.Exception.Message)
    }
    try {
        Stop-SkyboxVrPcProcess -OnlyIfThisSessionStarted
    } catch {
        Write-Warning ("Skybox PC client quit failed: {0}" -f $_.Exception.Message)
    }
}
