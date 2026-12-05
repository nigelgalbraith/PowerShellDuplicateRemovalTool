#requires -Version 5.1

# ==================================================
# PATH RESOLUTION
# ==================================================

function Resolve-DirectoryPath {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Path
    )
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'Select both directories.'
    }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    if ($Path -match '^~[\\/]') {
        $Path = Join-Path $HOME $Path.Substring(2)
    }
    if ($Path -notmatch '^(?:[a-zA-Z]:[\\/]|\\\\)') {
        throw 'Use absolute directory paths.'
    }
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($full)
    if ($full.TrimEnd('\','/') -eq $root.TrimEnd('\','/')) {
        throw 'Select a folder, not an entire drive or share.'
    }
    return $full.TrimEnd('\','/')
}


# ==================================================
# PATH SAFETY
# ==================================================

function Assert-SafePath {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $current = $Path
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $item.LinkType) {
                throw "Linked path not allowed: $current"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ($parent -eq $current) {
            break
        }
        $current = $parent
    }
}


function Test-DirectoryPaths {
    param(
        [Parameter(Mandatory)]
        [string]$Source,
        [Parameter(Mandatory)]
        [string]$Destination
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw 'Source directory does not exist.'
    }
    if ((Test-Path -LiteralPath $Destination) -and
        -not (Test-Path -LiteralPath $Destination -PathType Container)) {
        throw 'Destination is not a directory.'
    }
    if ($Source -eq $Destination -or
        $Source.StartsWith($Destination + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $Destination.StartsWith($Source + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Source and destination must not overlap.'
    }
    return [PSCustomObject]@{
        Source = $Source
        Destination = $Destination
    }
}


# ==================================================
# FILE DISCOVERY
# ==================================================

function Get-Files {
    param(
        [Parameter(Mandatory)]
        [string]$Directory
    )
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $files = New-Object 'System.Collections.Generic.List[System.IO.FileInfo]'
    $skipped = New-Object 'System.Collections.Generic.List[string]'
    $pending.Push($Directory)
    while ($pending.Count -gt 0) {
        foreach ($item in (Get-ChildItem -LiteralPath $pending.Pop() -Force -ErrorAction Stop)) {
            if ($item.Name -eq '.git' -or $item.LinkType) {
                $skipped.Add($item.FullName)
                continue
            }
            if ($item.PSIsContainer) {
                $pending.Push($item.FullName)
                continue
            }
            if ($item.Attributes -band [IO.FileAttributes]::Offline) {
                throw "Online-only file: $($item.FullName). Download files locally first."
            }
            $files.Add($item)
        }
    }
    return [PSCustomObject]@{
        Files = $files.ToArray()
        Skipped = $skipped.ToArray()
    }
}


# ==================================================
# FILE HASHING
# ==================================================

function Get-FileSHA256 {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
}


# ==================================================
# FILE CONTENT COMPARISON
# ==================================================

function Test-FileContents {
    param(
        [Parameter(Mandatory)]
        [string]$First,
        [Parameter(Mandatory)]
        [string]$Second
    )
    $a = [IO.File]::OpenRead($First)
    try {
        $b = [IO.File]::OpenRead($Second)
        try {
            if ($a.Length -ne $b.Length) {
                return $false
            }
            $x = New-Object byte[] 65536
            $y = New-Object byte[] 65536
            $cmp = [Collections.StructuralComparisons]::StructuralEqualityComparer
            while (($n = $a.Read($x, 0, $x.Length)) -gt 0) {
                $offset = 0
                while ($offset -lt $n) {
                    $r = $b.Read($y, $offset, $n - $offset)
                    if ($r -eq 0) {
                        return $false
                    }
                    $offset += $r
                }
                if (-not $cmp.Equals($x, $y)) {
                    return $false
                }
                [Array]::Clear($x, 0, $x.Length)
                [Array]::Clear($y, 0, $y.Length)
            }
            return $true
        }
        finally {
            $b.Dispose()
        }
    }
    finally {
        $a.Dispose()
    }
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Resolve-DirectoryPath'
    'Assert-SafePath'
    'Test-DirectoryPaths'
    'Get-Files'
    'Get-FileSHA256'
    'Test-FileContents'
)