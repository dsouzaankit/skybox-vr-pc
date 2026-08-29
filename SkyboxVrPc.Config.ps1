#Requires -Version 5.1
<#
.SYNOPSIS
  Load skybox_vr_pc.config.json (ShareName / SharePath) and shared Skybox client constants.

.NOTES
  Dot-source only. Importers typically load this first, then Process, MapPath, UnmapPath.
#>
$v = Get-Variable -Name SkyboxVrPcConfigDotSourced -Scope Script -ErrorAction SilentlyContinue
if ($null -ne $v -and $v.Value) { return }
$script:SkyboxVrPcConfigDotSourced = $true

$script:SkyboxBackendBaseUrl = 'http://127.0.0.1:8018'
$script:SkyboxRootNodeId = 'skybox'
$script:SkyboxSteamAppId = '1162750'
$script:SkyboxProcessNames = @('SKYBOX', 'Skybox', 'SkyboxVR', 'SkyboxDesktop', 'SKYBOX VR Video Player')
$script:SkyboxVrPcConfig = $null
$script:SkyboxVrPcConfigPath = $null
$script:SkyboxVrPcShareList = @()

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

function Resolve-SkyboxVrPcSharePath {
    param([string] $Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    $t = $Path.Trim()
    if ($t -match '^([A-Za-z]):\\?$') {
        return ($Matches[1].ToUpperInvariant() + ':')
    }
    return [System.IO.Path]::GetFullPath($t).TrimEnd('\')
}

function Test-SkyboxVrPcShareFolder {
    param([string] $ResolvedPath)
    if ([string]::IsNullOrWhiteSpace($ResolvedPath)) { return $false }
    if ($ResolvedPath -match '^[A-Za-z]:$') {
        return (Test-Path -LiteralPath ($ResolvedPath + '\') -PathType Container)
    }
    return (Test-Path -LiteralPath $ResolvedPath -PathType Container)
}

function ConvertTo-SkyboxVrPcShareEntry {
    param($Item)
    if ($null -eq $Item) { return $null }
    $name = [string]$Item.ShareName
    $path = [string]$Item.SharePath
    if ([string]::IsNullOrWhiteSpace($path) -and -not [string]::IsNullOrWhiteSpace($name)) {
        $path = $name
    }
    $resolved = Resolve-SkyboxVrPcSharePath -Path $path
    if ([string]::IsNullOrWhiteSpace($resolved)) { return $null }
    if ([string]::IsNullOrWhiteSpace($name)) {
        if ($resolved -match '^[A-Za-z]:$') {
            $name = $resolved + ':'
            $name = $resolved
        } else {
            $name = [System.IO.Path]::GetFileName($resolved)
        }
    }
    return [pscustomobject]@{
        ShareName = $name.Trim()
        SharePath = $resolved
    }
}

function Initialize-SkyboxVrPcConfig {
    param(
        [string] $ConfigPath = '',
        [string] $SharePath = '',
        [string] $ShareName = ''
    )
    $script:SkyboxVrPcConfigPath = Resolve-SkyboxVrPcConfigPath -Requested $ConfigPath
    $file = Import-SkyboxVrPcConfigFile -LiteralPath $script:SkyboxVrPcConfigPath
    $entries = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    $rawShares = $file.Shares
    $shareItems = @()
    if ($null -ne $rawShares) {
        $shareItems = @($rawShares)
    }
    foreach ($item in $shareItems) {
        $e = ConvertTo-SkyboxVrPcShareEntry -Item $item
        if ($null -eq $e) { continue }
        $key = $e.SharePath.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        [void]$entries.Add($e)
    }
    if ($entries.Count -eq 0) {
        $e = ConvertTo-SkyboxVrPcShareEntry -Item ([pscustomobject]@{
            ShareName = [string]$file.ShareName
            SharePath = [string]$file.SharePath
        })
        if ($null -ne $e) { [void]$entries.Add($e) }
    }
    if ($PSBoundParameters.ContainsKey('SharePath') -or $PSBoundParameters.ContainsKey('ShareName')) {
        if (-not [string]::IsNullOrWhiteSpace($SharePath) -or -not [string]::IsNullOrWhiteSpace($ShareName)) {
            $over = ConvertTo-SkyboxVrPcShareEntry -Item ([pscustomobject]@{
                ShareName = $ShareName
                SharePath = $(if ([string]::IsNullOrWhiteSpace($SharePath) -and $entries.Count -gt 0) { $entries[0].SharePath } else { $SharePath })
            })
            if ($null -ne $over) {
                if ($entries.Count -eq 0) {
                    [void]$entries.Add($over)
                } else {
                    $entries[0] = $over
                }
            }
        }
    }
    if ($entries.Count -eq 0) {
        throw "ShareName/SharePath or Shares[] is missing (set it in $($script:SkyboxVrPcConfigPath))."
    }
    $first = $entries[0]
    $script:SkyboxVrPcShareList = @($entries.ToArray())
    $script:SkyboxVrPcConfig = [pscustomobject]@{
        ConfigPath = $script:SkyboxVrPcConfigPath
        ShareName  = $first.ShareName
        SharePath  = $first.SharePath
        Shares     = $script:SkyboxVrPcShareList
    }
    return $script:SkyboxVrPcConfig
}

function Get-SkyboxVrPcConfig {
    if ($null -eq $script:SkyboxVrPcConfig) {
        [void](Initialize-SkyboxVrPcConfig)
    }
    return $script:SkyboxVrPcConfig
}

function Get-SkyboxVrPcShareTargets {
    param(
        [string] $SharePath = '',
        [string] $ShareName = '',
        [string] $ConfigPath = ''
    )
    if ($null -eq $script:SkyboxVrPcConfig -or $script:SkyboxVrPcShareList.Count -eq 0 -or
        -not [string]::IsNullOrWhiteSpace($ConfigPath)) {
        $init = @{ ConfigPath = $ConfigPath }
        if (-not [string]::IsNullOrWhiteSpace($SharePath)) { $init.SharePath = $SharePath }
        if (-not [string]::IsNullOrWhiteSpace($ShareName)) { $init.ShareName = $ShareName }
        [void](Initialize-SkyboxVrPcConfig @init)
    }
    $list = @($script:SkyboxVrPcShareList)
    if ($list.Count -eq 0) {
        $cfg = Get-SkyboxVrPcConfig
        $list = @([pscustomobject]@{ ShareName = $cfg.ShareName; SharePath = $cfg.SharePath })
    }
    $out = [System.Collections.Generic.List[object]]::new()
    foreach ($e in $list) {
        $full = Resolve-SkyboxVrPcSharePath -Path $e.SharePath
        [void]$out.Add([pscustomobject]@{
            ConfigPath = $cfg.ConfigPath
            ShareName  = $e.ShareName
            SharePath  = $full
        })
    }
    return @($out.ToArray())
}

function Get-SkyboxVrPcShareTarget {
    param(
        [string] $SharePath = '',
        [string] $ShareName = '',
        [string] $ConfigPath = '',
        [switch] $RequireFolder
    )
    $all = @(Get-SkyboxVrPcShareTargets -SharePath $SharePath -ShareName $ShareName -ConfigPath $ConfigPath)
    if ($all.Count -eq 0) {
        throw 'No AirScreen share is configured.'
    }
    $first = $all[0]
    if ($RequireFolder.IsPresent -and -not (Test-SkyboxVrPcShareFolder -ResolvedPath $first.SharePath)) {
        throw "Share folder not found: $($first.SharePath)"
    }
    return $first
}
