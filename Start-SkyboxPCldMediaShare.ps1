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
      if (-not (Map-SkyboxVrPcShare)) { throw 'Could not map AirScreen share' }
      # ... work ...
    } finally {
      [void](Unmap-SkyboxVrPcShare)
      Stop-SkyboxVrPcProcess -OnlyIfThisSessionStarted
    }

  ShareName / SharePath default from skybox_vr_pc.config.json.
  Does not touch 3d_fullsbs_trans or the playlist Skybox-started marker.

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

[void](Initialize-SkyboxVrPcConfig -ConfigPath $ConfigPath -SharePath $SharePath -ShareName $ShareName)
$target = Get-SkyboxVrPcShareTarget -RequireFolder

function Wait-SkyboxVrPcUserExit {
    param([string] $ShareName)
    Write-Host ''
    Write-Host ("AirScreen share is active. Press Enter or Ctrl+C to unmap {0} and exit." -f $ShareName)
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
    Write-Host ("Skybox AirScreen share: {0} (name {1}; config {2})" -f $target.SharePath, $target.ShareName, $target.ConfigPath)
    $started = Start-SkyboxVrPcProcess
    if (-not $started -and -not (Test-SkyboxBackendReachable)) {
        throw 'SKYBOX VR desktop local API is not reachable; cannot add the AirScreen share.'
    }
    if (-not (Map-SkyboxVrPcShare)) {
        throw "Could not add AirScreen share $($target.SharePath)"
    }
    Wait-SkyboxVrPcUserExit -ShareName $target.ShareName
} finally {
    Stop-SkyboxPcClientMinimizeWatch
    try {
        [void](Unmap-SkyboxVrPcShare)
    } catch {
        Write-Warning ("Skybox PC client mapping cleanup on quit failed: {0}" -f $_.Exception.Message)
    }
    try {
        Stop-SkyboxVrPcProcess -OnlyIfThisSessionStarted
    } catch {
        Write-Warning ("Skybox PC client quit failed: {0}" -f $_.Exception.Message)
    }
}
