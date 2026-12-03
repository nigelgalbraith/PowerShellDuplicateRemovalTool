function Resolve-DirectoryPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'Select both directories.' }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    if ($Path -match '^~[\\/]') { $Path = Join-Path $HOME $Path.Substring(2) }
    if ($Path -notmatch '^(?:[a-zA-Z]:[\\/]|\\\\)') { throw 'Use absolute directory paths.' }
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($full)
    if ($full -eq $root) { throw 'Select a folder, not an entire drive or share.' }
    $full.TrimEnd('\','/')
}
function Assert-SafePath([string]$Path) {
    $current = $Path
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $item.LinkType) { throw "Linked path not allowed: $current" }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ($parent -eq $current) { break }
        $current = $parent
    }
}
function Test-DirectoryPaths($Source, $Destination) {
    $s = Resolve-DirectoryPath $Source
    $d = Resolve-DirectoryPath $Destination
    if (!(Test-Path -LiteralPath $s -PathType Container)) { throw 'Source directory does not exist.' }
    if ((Test-Path -LiteralPath $d) -and !(Test-Path -LiteralPath $d -PathType Container)) { throw 'Destination is not a directory.' }
    if ($s -eq $d -or $s.StartsWith($d+'\',[StringComparison]::OrdinalIgnoreCase) -or $d.StartsWith($s+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Source and destination must not overlap.' }
    Assert-SafePath $s
    Assert-SafePath $d
    [pscustomobject]@{Source=$s; Destination=$d}
}
function Get-Files([string]$Directory, [scriptblock]$Log) {
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Directory)
    while ($pending.Count) {
        foreach ($item in (Get-ChildItem -LiteralPath $pending.Pop() -Force -ErrorAction Stop)) {
            if ($item.Name -eq '.git' -or $item.LinkType) { & $Log "[SKIP] $($item.FullName)"; continue }
            if ($item.PSIsContainer) { $pending.Push($item.FullName); continue }
            if ($item.Attributes -band [IO.FileAttributes]::Offline) { throw "Online-only file: $($item.FullName). Download files locally first." }
            $item
        }
    }
}
function Get-FileSHA256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
}
function Test-FileContents([string]$First, [string]$Second) {
    $a = [IO.File]::OpenRead($First)
    try {
        $b = [IO.File]::OpenRead($Second)
        try {
            if ($a.Length -ne $b.Length) { return $false }
            $x = New-Object byte[] 65536
            $y = New-Object byte[] 65536
            $cmp = [Collections.StructuralComparisons]::StructuralEqualityComparer
            while (($n = $a.Read($x,0,$x.Length)) -gt 0) {
                $offset = 0
                while ($offset -lt $n) { $r = $b.Read($y,$offset,$n-$offset); if (!$r) { return $false }; $offset += $r }
                if (!$cmp.Equals($x,$y)) { return $false }
                [Array]::Clear($x,0,$x.Length)
                [Array]::Clear($y,0,$y.Length)
            }
            return $true
        } finally { $b.Dispose() }
    } finally { $a.Dispose() }
}
Export-ModuleMember -Function Resolve-DirectoryPath, Assert-SafePath, Test-DirectoryPaths, Get-Files, Get-FileSHA256, Test-FileContents
