#Requires -Version 5.1
<#
.SYNOPSIS
  Load skybox_vr_pc.config.json (ShareName / SharePath) and shared Skybox client constants.

.NOTES
  Dot-source only. Importers typically load this first, then Process, MapPath, UnmapPath.
#>
if ($script:SkyboxVrPcConfigDotSourced) { return }
$script:SkyboxVrPcConfigDotSourced = $true

$script:SkyboxBackendBaseUrl = 'http://127.0.0.1:8018'
$script:SkyboxRootNodeId = 'skybox'
$script:SkyboxSteamAppId = '1162750'
$script:SkyboxProcessNames = @('SKYBOX', 'Skybox', 'SkyboxVR', 'SkyboxDesktop', 'SKYBOX VR Video Player')
$script:SkyboxVrPcConfig = $null
$script:SkyboxVrPcConfigPath = $null

function Get-SkyboxVrPcRoot {
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { return $PSScriptRoot }
    return (Get-Location).Path
}

function Resolve-SkyboxVrPcConfigPath {
    param([string] $Requested)
    if (-not [string]::IsNullOrWhiteSpace($Requested)) {
        return [System.IO.Path]::GetFullPath($Requested.Trim())
    }
    return (Join-Path (Get-SkyboxVrPcRoot) 'skybox_vr_pc.config.json')
}

function Import-SkyboxVrPcConfigFile {
    param([Parameter(Mandatory = $true)][string] $LiteralPath)
    if (-not (Test-Path -LiteralPath $LiteralPath -PathType Leaf)) {
        throw "Config file not found: $LiteralPath"
    }
    $raw = Get-Content -LiteralPath $LiteralPath -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw "Config file is empty: $LiteralPath"
    }
    return ($raw | ConvertFrom-Json)
}

function Initialize-SkyboxVrPcConfig {
    param(
        [string] $ConfigPath = '',
        [string] $SharePath = '',
        [string] $ShareName = ''
    )
    $script:SkyboxVrPcConfigPath = Resolve-SkyboxVrPcConfigPath -Requested $ConfigPath
    $file = Import-SkyboxVrPcConfigFile -LiteralPath $script:SkyboxVrPcConfigPath
    $name = $ShareName
    $path = $SharePath
    if ([string]::IsNullOrWhiteSpace($name)) { $name = [string]$file.ShareName }
    if ([string]::IsNullOrWhiteSpace($path)) { $path = [string]$file.SharePath }
    if ([string]::IsNullOrWhiteSpace($name)) {
        throw "ShareName is missing (set it in $($script:SkyboxVrPcConfigPath) or pass -ShareName)."
    }
    if ([string]::IsNullOrWhiteSpace($path)) {
        throw "SharePath is missing (set it in $($script:SkyboxVrPcConfigPath) or pass -SharePath)."
    }
    $script:SkyboxVrPcConfig = [pscustomobject]@{
        ConfigPath = $script:SkyboxVrPcConfigPath
        ShareName  = $name.Trim()
        SharePath  = $path.Trim()
    }
    return $script:SkyboxVrPcConfig
}

function Get-SkyboxVrPcConfig {
    if ($null -eq $script:SkyboxVrPcConfig) {
        [void](Initialize-SkyboxVrPcConfig)
    }
    return $script:SkyboxVrPcConfig
}

function Get-SkyboxVrPcShareTarget {
    param(
        [string] $SharePath = '',
        [string] $ShareName = '',
        [string] $ConfigPath = '',
        [switch] $RequireFolder
    )
    if ($null -eq $script:SkyboxVrPcConfig -or -not [string]::IsNullOrWhiteSpace($ConfigPath) -or
        -not [string]::IsNullOrWhiteSpace($SharePath) -or -not [string]::IsNullOrWhiteSpace($ShareName)) {
        [void](Initialize-SkyboxVrPcConfig -ConfigPath $ConfigPath -SharePath $SharePath -ShareName $ShareName)
    }
    $cfg = Get-SkyboxVrPcConfig
    $full = [System.IO.Path]::GetFullPath($cfg.SharePath.Trim()).TrimEnd('\')
    if ($RequireFolder.IsPresent -and -not (Test-Path -LiteralPath $full -PathType Container)) {
        throw "Share folder not found: $full"
    }
    return [pscustomobject]@{
        ConfigPath = $cfg.ConfigPath
        ShareName  = $cfg.ShareName
        SharePath  = $full
    }
}
