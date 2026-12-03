Import-Module (Join-Path $PSScriptRoot 'FileUtils.psm1')
function Find-DuplicateFiles($Source, [bool]$KeepOldest, [scriptblock]$Log, [scriptblock]$Progress) {
    $files = @(Get-Files $Source $Log)
    & $Log "Files found: $($files.Count)"
    $done = 0
    foreach ($group in ($files | Group-Object Length)) {
        if ($group.Count -lt 2) { $done += $group.Count; & $Progress $done $files.Count; continue }
        $seen = @{}
        $ordered = $group.Group | Sort-Object @{Expression='CreationTimeUtc'; Descending=(!$KeepOldest)}, FullName
        foreach ($file in $ordered) {
            $hash = Get-FileSHA256 $file.FullName
            $match = $null
            if ($seen.ContainsKey($hash)) {
                foreach ($candidate in $seen[$hash]) {
                    if (Test-FileContents $candidate $file.FullName) { $match = $candidate; break }
                }
            }
            if ($match) {
                & $Log "Duplicate: $($file.FullName)"
                & $Log "  Retain: $match"
                [pscustomobject]@{Path=$file.FullName; Retained=$match; Hash=$hash}
            } else { $seen[$hash] = @($seen[$hash] | Where-Object { $_ }) + @($file.FullName) }
            $done++
            & $Progress $done $files.Count
        }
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
Export-ModuleMember -Function Find-DuplicateFiles, Move-DuplicateFiles
