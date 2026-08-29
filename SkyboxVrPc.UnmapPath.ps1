#Requires -Version 5.1
<#
.SYNOPSIS
  Remove the configured Skybox AirScreen Add-folders share. Does not quit Skybox.
#>
$v = Get-Variable -Name SkyboxVrPcUnmapPathDotSourced -Scope Script -ErrorAction SilentlyContinue
if ($null -ne $v -and $v.Value) { return }
$script:SkyboxVrPcUnmapPathDotSourced = $true

. (Join-Path $PSScriptRoot 'SkyboxVrPc.MapPath.ps1')

function Unmap-SkyboxVrPcShare {
    param(
        [string] $SharePath = '',
        [string] $ShareName = '',
        [string] $ConfigPath = '',
        [switch] $All
    )
    $targets = @()
    if ($All.IsPresent -and [string]::IsNullOrWhiteSpace($SharePath) -and [string]::IsNullOrWhiteSpace($ShareName)) {
        $targets = @(Get-SkyboxVrPcShareTargets -ConfigPath $ConfigPath)
    } else {
        $targets = @(Get-SkyboxVrPcShareTarget -SharePath $SharePath -ShareName $ShareName -ConfigPath $ConfigPath)
    }
    $ok = $true
    foreach ($target in $targets) {
        if (-not (Sync-SkyboxVrPcShareMapping -ExpectedRoot $target.SharePath -ShareName $target.ShareName -Removed)) {
            $ok = $false
        }
    }
    return $ok
}
