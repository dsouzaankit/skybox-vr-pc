#Requires -Version 5.1
<#
.SYNOPSIS
  Add the configured folder as a Skybox AirScreen Add-folders share.
  Does not start Skybox; call Start-SkyboxVrPcProcess first.
#>
$v = Get-Variable -Name SkyboxVrPcMapPathDotSourced -Scope Script -ErrorAction SilentlyContinue
if ($null -ne $v -and $v.Value) { return }
$script:SkyboxVrPcMapPathDotSourced = $true

. (Join-Path $PSScriptRoot 'SkyboxVrPc.Process.ps1')

function Get-SkyboxRootLocalFolderMappings {
    $payload = @{
        base_parameters = @{
            id         = $script:SkyboxRootNodeId
            query_type = 'children'
        }
        parameters      = @{}
    }
    $data = Invoke-SkyboxBackendJson -Path '/node_info' -Method POST -Body $payload
    $children = @()
    if ($null -ne $data -and $null -ne $data.child_nodes) {
        $children = @($data.child_nodes)
    }
    $folders = [System.Collections.Generic.List[object]]::new()
    foreach ($child in $children) {
        $nodeType = [string]$child.node_type
        if ($nodeType -ne 'local_dir_node') { continue }
        $localPath = $null
        $childId = [string]$child.id
        if (-not [string]::IsNullOrWhiteSpace($childId)) {
            try {
                $infoPayload = @{
                    base_parameters = @{
                        id         = $childId
                        query_type = 'info'
                    }
                    parameters      = @{}
                }
                $info = Invoke-SkyboxBackendJson -Path '/node_info' -Method POST -Body $infoPayload
                if ($null -ne $info -and $null -ne $info.node_info) {
                    $localPath = [string]$info.node_info.localfs_path
                }
            } catch { }
        }
        if ([string]::IsNullOrWhiteSpace($localPath)) {
            $localPath = [string]$child.name
        }
        [void]$folders.Add([pscustomobject]@{
            Id        = $childId
            Name      = [string]$child.name
            LocalPath = $localPath
        })
    }
    return @($folders)
}

function Test-SkyboxPathIsConfiguredShare {
    param(
        [string] $Path,
        [string] $ShareName,
        [string] $ExpectedRoot = ''
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $n = $Path.Trim().TrimEnd('\')
    if (-not [string]::IsNullOrWhiteSpace($ExpectedRoot)) {
        if ($n.Equals($ExpectedRoot.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $leaf = [regex]::Escape($ShareName.Trim())
    return [bool]($n -match ("(?i)(?:^|[\\/]){0}$" -f $leaf))
}

function Remove-SkyboxLocalFolderNode {
    param([Parameter(Mandatory = $true)][string] $NodeId)
    $payload = @{
        base_parameters = @{
            id   = $NodeId
            type = 'this'
        }
        parameters      = @{}
    }
    [void](Invoke-SkyboxBackendJson -Path '/node' -Method DELETE -Body $payload)
}

function Add-SkyboxLocalFolderNode {
    param(
        [Parameter(Mandatory = $true)][string] $LocalPath,
        [Parameter(Mandatory = $true)][string] $Name
    )
    $payload = @{
        base_parameters = @{
            parent_id = $script:SkyboxRootNodeId
            node_type = 'local_dir_node'
            name      = $Name
        }
        parameters      = @{
            localfs_path = $LocalPath.TrimEnd('\')
        }
    }
    return (Invoke-SkyboxBackendJson -Path '/node' -Method POST -Body $payload)
}

function Sync-SkyboxVrPcShareMapping {
    param(
        [string] $ExpectedRoot = '',
        [string] $ShareName = '',
        [switch] $Removed
    )
    $expected = if ([string]::IsNullOrWhiteSpace($ExpectedRoot)) { '' } else { $ExpectedRoot.TrimEnd('\') }
    if (-not (Test-SkyboxBackendReachable)) {
        if ($Removed.IsPresent) {
            Write-Warning ("Skybox PC client is not reachable (http://127.0.0.1:8018). Could not remove {0} Add-folders mapping(s)." -f $ShareName)
        } else {
            Write-Warning ("Skybox PC client is not reachable (http://127.0.0.1:8018). Could not add/update {0}. If Skybox is open, add {1} under Add folders." -f $ShareName, $expected)
        }
        return $false
    }
    $folders = @()
    try {
        $folders = @(Get-SkyboxRootLocalFolderMappings)
    } catch {
        if ($Removed.IsPresent) {
            Write-Warning ("Skybox PC client folder list could not be read; {0} mapping(s) were not removed: {1}" -f $ShareName, $_.Exception.Message)
        } else {
            Write-Warning ("Skybox PC client is running but its folder list could not be read: {0}. Add {1} under Add folders if it is missing." -f $_.Exception.Message, $expected)
        }
        return $false
    }
    $shareHits = @(
        $folders | Where-Object {
            (Test-SkyboxPathIsConfiguredShare -Path $_.LocalPath -ShareName $ShareName -ExpectedRoot $expected) -or
            (Test-SkyboxPathIsConfiguredShare -Path $_.Name -ShareName $ShareName -ExpectedRoot $expected)
        }
    )
    $liveHits = @()
    $staleHits = @()
    if ($Removed.IsPresent) {
        $staleHits = $shareHits
    } else {
        $liveHits = @(
            $shareHits | Where-Object {
                -not [string]::IsNullOrWhiteSpace($_.LocalPath) -and
                $_.LocalPath.TrimEnd('\').Equals($expected, [StringComparison]::OrdinalIgnoreCase)
            }
        )
        $staleHits = @(
            $shareHits | Where-Object {
                $p = [string]$_.LocalPath
                [string]::IsNullOrWhiteSpace($p) -or
                -not $p.TrimEnd('\').Equals($expected, [StringComparison]::OrdinalIgnoreCase)
            }
        )
    }
    $ok = $true
    foreach ($stale in $staleHits) {
        if ([string]::IsNullOrWhiteSpace($stale.Id)) { continue }
        try {
            Remove-SkyboxLocalFolderNode -NodeId $stale.Id
            $verb = if ($Removed.IsPresent) { "removed $ShareName mapping" } else { "removed stale $ShareName mapping" }
            Write-Host ("Skybox PC client: {0} {1}." -f $verb, $stale.LocalPath)
        } catch {
            $ok = $false
            Write-Warning ("Skybox PC client: could not remove mapping {0} (id {1}): {2}. Remove it in Add folders." -f `
                $stale.LocalPath, $stale.Id, $_.Exception.Message)
        }
    }
    if ($Removed.IsPresent) {
        return $ok
    }
    if ($liveHits.Count -gt 0) {
        Write-Host ("Skybox PC client: Add-folders already has {0}." -f $expected)
        return $true
    }
    if ([string]::IsNullOrWhiteSpace($expected)) { return $false }
    try {
        [void](Add-SkyboxLocalFolderNode -LocalPath $expected -Name $ShareName)
        Write-Host ("Skybox PC client: added Add-folders mapping {0}." -f $expected)
        return $true
    } catch {
        Write-Warning ("Skybox PC client: could not add {0}: {1}. Add it manually under Add folders." -f `
            $expected, $_.Exception.Message)
        return $false
    }
}

function Map-SkyboxVrPcShare {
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
    $mapped = 0
    foreach ($target in $targets) {
        if (-not (Test-SkyboxVrPcShareFolder -ResolvedPath $target.SharePath)) {
            Write-Warning ("Share folder not found ({0}); still requesting Add-folders {1}." -f $target.SharePath, $target.ShareName)
        }
        Write-Host ("[skybox] Map {0} -> {1}" -f $target.ShareName, $target.SharePath)
        if (Sync-SkyboxVrPcShareMapping -ExpectedRoot $target.SharePath -ShareName $target.ShareName) {
            $mapped++
        } else {
            $ok = $false
        }
    }
    if ($All.IsPresent) { return ($mapped -gt 0 -and $ok) -or ($mapped -gt 0) }
    return ($mapped -gt 0)
}
