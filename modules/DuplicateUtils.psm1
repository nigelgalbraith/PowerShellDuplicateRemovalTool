#requires -Version 5.1

# ==================================================
# FILE GROUPING
# ==================================================

function Get-DuplicateSizeGroups {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.IO.FileInfo[]]$Files
    )
    $Files |
        Group-Object -Property Length |
        Where-Object { $_.Count -gt 1 }
}


function Get-DuplicateHashGroups {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Files
    )
    $Files |
        Group-Object -Property Hash |
        Where-Object { $_.Count -gt 1 }
}


# ==================================================
# COPY NAME IDENTIFICATION
# ==================================================

function Get-CopyOriginalName {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )
    $stem = [IO.Path]::GetFileNameWithoutExtension($Name)
    $extension = [IO.Path]::GetExtension($Name)
    $original = $stem `
        -replace '^Copy of\s+', '' `
        -replace '\s+-\s+Copy(?:\s*\(\d+\))?$', '' `
        -replace '\s+\(\d+\)$', ''
    if ($original -ne $stem -and $original) {
        return ($original + $extension)
    }
}


# ==================================================
# DUPLICATE CLASSIFICATION
# ==================================================

function New-DuplicateCandidates {
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [System.IO.FileInfo[]]$Files,
        [Parameter(Mandatory)]
        [string]$Hash,
        [Parameter(Mandatory)]
        [bool]$KeepOldest,
        [Parameter(Mandatory)]
        [hashtable]$OriginalNames
    )
    $anchors = New-Object 'System.Collections.Generic.List[object]'
    $duplicates = New-Object 'System.Collections.Generic.List[object]'
    $ordered = @(
        $Files |
            Sort-Object @{Expression = 'CreationTimeUtc'; Descending = (-not $KeepOldest)}, FullName
    )
    foreach ($directory in ($ordered | Group-Object DirectoryName)) {
        $members = @($directory.Group)
        $names = @{}
        foreach ($file in $members) {
            $names[$file.Name] = $file
        }
        $copies = @{}
        foreach ($file in $members) {
            $original = $OriginalNames[$file.FullName]
            if ($original -and $names.ContainsKey($original)) {
                $copies[$file.FullName] = $names[$original]
            }
        }
        $obvious = @{}
        foreach ($file in $members) {
            if ($copies.ContainsKey($file.FullName) -and
                -not $copies.ContainsKey($copies[$file.FullName].FullName) -and
                $file.Length -gt 0) {
                $obvious[$file.FullName] = $copies[$file.FullName]
            }
        }
        $independent = @(
            $members |
                Where-Object { -not $obvious.ContainsKey($_.FullName) }
        )
        $anchor = $independent[0]
        $anchors.Add($anchor)
        foreach ($file in $members) {
            if ($file.FullName -eq $anchor.FullName) {
                continue
            }
            $category = 'SameDirectoryOther'
            $retained = $anchor.FullName
            if ($obvious.ContainsKey($file.FullName)) {
                $category = 'SameDirectoryCopy'
                $retained = $obvious[$file.FullName].FullName
            }
            $duplicates.Add([PSCustomObject]@{
                Path = $file.FullName
                Retained = $retained
                Hash = $Hash
                Size = [long]$file.Length
                Category = $category
            })
        }
    }
    $orderedAnchors = @(
        $anchors |
            Sort-Object @{Expression = 'CreationTimeUtc'; Descending = (-not $KeepOldest)}, FullName
    )
    $finalAnchor = $orderedAnchors[0]
    foreach ($file in ($orderedAnchors | Select-Object -Skip 1)) {
        $category = if ($file.Name -eq $finalAnchor.Name) {
            'CrossDirectorySameName'
        }
        else {
            'CrossDirectoryOther'
        }
        $duplicates.Add([PSCustomObject]@{
            Path = $file.FullName
            Retained = $finalAnchor.FullName
            Hash = $Hash
            Size = [long]$file.Length
            Category = $category
        })
    }
    return $duplicates.ToArray()
}


# ==================================================
# DUPLICATE SELECTION
# ==================================================

function Resolve-DuplicateSelection {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Duplicates,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Selected
    )
    $byPath = @{}
    foreach ($duplicate in $Duplicates) {
        $byPath[$duplicate.Path] = $duplicate
    }
    $selectedPaths = @{}
    foreach ($duplicate in $Selected) {
        if (-not $byPath.ContainsKey($duplicate.Path)) {
            throw 'Unknown duplicate selection.'
        }
        $selectedPaths[$duplicate.Path] = $true
    }
    foreach ($selection in $Selected) {
        $duplicate = $byPath[$selection.Path]
        $retained = $duplicate.Retained
        $visited = @{}
        $visited[$duplicate.Path] = $true
        while ($retained -and $selectedPaths.ContainsKey($retained)) {
            if ($visited.ContainsKey($retained)) {
                throw 'Circular duplicate retention plan.'
            }
            $visited[$retained] = $true
            $retained = $byPath[$retained].Retained
        }
        if (-not $retained -or $retained -eq $duplicate.Path) {
            throw 'No retained file in duplicate group.'
        }
        [PSCustomObject]@{
            Path = $duplicate.Path
            Retained = $retained
            Hash = $duplicate.Hash
            Size = $duplicate.Size
            Category = $duplicate.Category
        }
    }
}


# ==================================================
# DESTINATION PATH CONSTRUCTION
# ==================================================

function Get-DuplicateDestinationPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$Source,
        [Parameter(Mandatory)]
        [string]$Destination
    )
    $sourcePath = [IO.Path]::GetFullPath($Source).TrimEnd('\','/')
    $destinationPath = [IO.Path]::GetFullPath($Destination).TrimEnd('\','/')
    $filePath = [IO.Path]::GetFullPath($Path)
    $sourcePrefix = $sourcePath + '\'
    if (-not $filePath.StartsWith($sourcePrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "File is outside the source directory: $filePath"
    }
    $relativePath = $filePath.Substring($sourcePrefix.Length)
    $target = [IO.Path]::GetFullPath(
        (Join-Path $destinationPath $relativePath)
    )
    if (-not $target.StartsWith($destinationPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Invalid destination path: $target"
    }
    return $target
}


# ==================================================
# DESTINATION COLLISION HANDLING
# ==================================================

function Get-AvailableDestinationPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $target = $Path
    $parent = Split-Path -Parent $Path
    $base = [IO.Path]::GetFileNameWithoutExtension($Path)
    $extension = [IO.Path]::GetExtension($Path)
    $index = 1
    while (Test-Path -LiteralPath $target) {
        $target = Join-Path $parent ('{0}_{1}{2}' -f $base, $index, $extension)
        $index++
    }
    return $target
}


# ==================================================
# DUPLICATE FILE MOVEMENT
# ==================================================

function Move-DuplicateFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$Destination,
        [Parameter(Mandatory)]
        [string]$Hash
    )
    [IO.File]::Move($Path, $Destination)
    return [PSCustomObject]@{
        Path = $Destination
        Hash = $Hash
    }
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Get-DuplicateSizeGroups'
    'Get-DuplicateHashGroups'
    'Get-CopyOriginalName'
    'New-DuplicateCandidates'
    'Resolve-DuplicateSelection'
    'Get-DuplicateDestinationPath'
    'Get-AvailableDestinationPath'
    'Move-DuplicateFile'
)