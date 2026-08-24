#Requires -Version 5.1
<#
.SYNOPSIS
  Remove the configured Skybox AirScreen Add-folders share. Does not quit Skybox.
#>
if ($script:SkyboxVrPcUnmapPathDotSourced) { return }
$script:SkyboxVrPcUnmapPathDotSourced = $true

. (Join-Path $PSScriptRoot 'SkyboxVrPc.MapPath.ps1')

function Unmap-SkyboxVrPcShare {
    param(
        [string] $SharePath = '',
        [string] $ShareName = '',
        [string] $ConfigPath = ''
    )
    $target = Get-SkyboxVrPcShareTarget -SharePath $SharePath -ShareName $ShareName -ConfigPath $ConfigPath
    return [bool](Sync-SkyboxVrPcShareMapping -ExpectedRoot $target.SharePath -ShareName $target.ShareName -Removed)
}
