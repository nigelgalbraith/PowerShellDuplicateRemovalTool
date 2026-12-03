Import-Module (Join-Path $PSScriptRoot 'FileUtils.psm1')

# A copy suffix is evidence of an accidental copy only when the original
# filename exists in the same directory and has verified identical content.
function Get-CopyOriginalName([string]$Name) {
    $stem = [IO.Path]::GetFileNameWithoutExtension($Name)
    $ext = [IO.Path]::GetExtension($Name)
    $original = $stem -replace '^Copy of\s+', '' -replace '\s+-\s+Copy(?:\s*\(\d+\))?$', '' -replace '\s+\(\d+\)$', ''
    if ($original -ne $stem -and $original) { return ($original + $ext) }
}

function New-DuplicateCandidates($Files, [string]$Hash, [bool]$KeepOldest) {
    $anchors = New-Object 'System.Collections.Generic.List[object]'
    $local = New-Object 'System.Collections.Generic.List[object]'
    $ordered = @($Files | Sort-Object @{Expression='CreationTimeUtc'; Descending=(!$KeepOldest)}, FullName)
    foreach ($directory in ($ordered | Group-Object DirectoryName)) {
        $members = @($directory.Group)
        $names = @{}
        foreach ($file in $members) { $names[$file.Name] = $file }
        $copies = @{}
        foreach ($file in $members) {
            $original = Get-CopyOriginalName $file.Name
            if ($original -and $names.ContainsKey($original)) { $copies[$file.FullName] = $names[$original] }
        }
        # Only classify direct copies of a non-copy original as obvious.
        $obvious = @{}
        foreach ($file in $members) {
            if ($copies.ContainsKey($file.FullName) -and !$copies.ContainsKey($copies[$file.FullName].FullName) -and $file.Length -gt 0) {
                $obvious[$file.FullName] = $copies[$file.FullName]
            }
        }
        $independent = @($members | Where-Object { !$obvious.ContainsKey($_.FullName) })
        $anchor = $independent[0]
        $anchors.Add($anchor)
        foreach ($file in $members) {
            if ($file.FullName -eq $anchor.FullName) { continue }
            $category = 'SameDirectoryOther'
            $retained = $anchor.FullName
            if ($obvious.ContainsKey($file.FullName)) {
                $category = 'SameDirectoryCopy'
                $retained = $obvious[$file.FullName].FullName
            }
            $local.Add([pscustomobject]@{Path=$file.FullName; Retained=$retained; Hash=$Hash; Size=[long]$file.Length; Category=$category})
        }
    }
    $orderedAnchors = @($anchors | Sort-Object @{Expression='CreationTimeUtc'; Descending=(!$KeepOldest)}, FullName)
    $finalAnchor = $orderedAnchors[0]
    foreach ($file in $orderedAnchors | Select-Object -Skip 1) {
        $category = if ($file.Name -eq $finalAnchor.Name) { 'CrossDirectorySameName' } else { 'CrossDirectoryOther' }
        $local.Add([pscustomobject]@{Path=$file.FullName; Retained=$finalAnchor.FullName; Hash=$Hash; Size=[long]$file.Length; Category=$category})
    }
    $local
}

function Find-DuplicateFiles($Source, [bool]$KeepOldest, [scriptblock]$Log, [scriptblock]$Progress) {
    $files = @(Get-Files $Source $Log)
    & $Log "Files found: $($files.Count)"
    $done = 0
    foreach ($group in ($files | Group-Object Length)) {
        if ($group.Count -lt 2) { $done += $group.Count; & $Progress $done $files.Count; continue }
        $seen = @{}
        foreach ($file in $group.Group) {
            $hash = Get-FileSHA256 $file.FullName
            $match = $null
            foreach ($candidate in $seen[$hash]) {
                if (Test-FileContents $candidate[0].FullName $file.FullName) { $match = $candidate; break }
            }
            if ($null -eq $match) {
                $match = New-Object 'System.Collections.Generic.List[object]'
                if (!$seen.ContainsKey($hash)) { $seen[$hash] = New-Object 'System.Collections.Generic.List[object]' }
                $seen[$hash].Add($match)
            }
            $match.Add($file)
            $done++
            & $Progress $done $files.Count
        }
        foreach ($hash in $seen.Keys) {
            foreach ($matched in $seen[$hash]) {
                if ($matched.Count -lt 2) { continue }
                foreach ($duplicate in (New-DuplicateCandidates $matched $hash $KeepOldest)) {
                    & $Log "Duplicate [$($duplicate.Category)]: $($duplicate.Path)"
                    & $Log "  Retain: $($duplicate.Retained)"
                    $duplicate
                }
            }
        }
    }
}

# Resolve retention chains against the final selection, not the original scan.
function Resolve-DuplicateSelection($Duplicates, $Selected) {
    $byPath = @{}
    foreach ($duplicate in $Duplicates) { $byPath[$duplicate.Path] = $duplicate }
    $selectedPaths = @{}
    foreach ($duplicate in $Selected) {
        if (!$byPath.ContainsKey($duplicate.Path)) { throw 'Unknown duplicate selection.' }
        $selectedPaths[$duplicate.Path] = $true
    }
    foreach ($duplicate in $Selected) {
        $retained = $duplicate.Retained
        $visited = @{}; $visited[$duplicate.Path] = $true
        while ($selectedPaths.ContainsKey($retained)) {
            if ($visited.ContainsKey($retained)) { throw 'Circular duplicate retention plan.' }
            $visited[$retained] = $true
            $retained = $byPath[$retained].Retained
        }
        if (!$retained -or $retained -eq $duplicate.Path) { throw 'No retained file in duplicate group.' }
        [pscustomobject]@{Path=$duplicate.Path; Retained=$retained; Hash=$duplicate.Hash; Size=$duplicate.Size; Category=$duplicate.Category}
    }
}

function Move-DuplicateFiles($Duplicates, $Source, $Destination, [scriptblock]$Log, [scriptblock]$Progress) {
    $done = 0
    foreach ($duplicate in $Duplicates) {
        Assert-SafePath $duplicate.Path
        Assert-SafePath $duplicate.Retained
        if ((Get-FileSHA256 $duplicate.Path) -ne $duplicate.Hash -or (Get-FileSHA256 $duplicate.Retained) -ne $duplicate.Hash -or !(Test-FileContents $duplicate.Path $duplicate.Retained)) { throw "File changed after scan: $($duplicate.Path)" }
        $target = Join-Path $Destination $duplicate.Path.Substring($Source.Length+1)
        $parent = Split-Path $target -Parent
        Assert-SafePath $parent
        [IO.Directory]::CreateDirectory($parent) | Out-Null
        $base = [IO.Path]::GetFileNameWithoutExtension($target)
        $ext = [IO.Path]::GetExtension($target)
        $i = 1
        while (Test-Path -LiteralPath $target) { $target = Join-Path $parent ('{0}_{1}{2}' -f $base,$i,$ext); $i++ }
        [IO.File]::Move($duplicate.Path,$target)
        & $Log "Moved: $($duplicate.Path) -> $target"
        [pscustomobject]@{Path=$target; Hash=$duplicate.Hash}
        $done++
        & $Progress $done $Duplicates.Count
    }
}
Export-ModuleMember -Function Find-DuplicateFiles, Move-DuplicateFiles, New-DuplicateCandidates, Resolve-DuplicateSelection
