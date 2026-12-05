#requires -Version 5.1

# ==================================================
# ARCHIVE PATH
# ==================================================

function Get-ArchivePath {
    param(
        [Parameter(Mandatory)]
        [string]$Destination,
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Name
    )
    if ([string]::IsNullOrWhiteSpace($Name) -or
        $Name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
        $Name.TrimEnd('.') -ne $Name -or
        $Name.Trim() -ne $Name) {
        throw 'Invalid archive name.'
    }
    if ($Name.EndsWith('.zip', [StringComparison]::OrdinalIgnoreCase)) {
        $Name = $Name.Substring(0, $Name.Length - 4)
    }
    if ([string]::IsNullOrWhiteSpace($Name) -or
        $Name.TrimEnd('.') -ne $Name -or
        $Name.Trim() -ne $Name -or
        $Name -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') {
        throw 'Invalid archive name.'
    }
    $path = Join-Path $Destination ($Name + '.zip')
    if (Test-Path -LiteralPath $path) {
        $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
        $identifier = [guid]::NewGuid().ToString('N').Substring(0, 8)
        $path = Join-Path $Destination (
            '{0}_{1}_{2}.zip' -f $Name, $timestamp, $identifier
        )
    }
    return $path
}


# ==================================================
# ARCHIVE ENTRY CONSTRUCTION
# ==================================================

function Get-ArchiveEntries {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Files,
        [Parameter(Mandatory)]
        [string]$Destination
    )
    $root = [IO.Path]::GetFullPath($Destination).TrimEnd('\', '/')
    $prefix = $root + '\'
    $entries = @{}
    foreach ($file in $Files) {
        $path = [IO.Path]::GetFullPath($file.Path)
        if (-not $path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "File is outside the archive directory: $path"
        }
        $relative = $path.Substring($prefix.Length).Replace('\', '/')
        if ($entries.ContainsKey($relative)) {
            throw "Duplicate archive entry: $relative"
        }
        $entries[$relative] = $true
        [PSCustomObject]@{
            Path = $path
            EntryName = $relative
            Hash = $file.Hash
        }
    }
}


# ==================================================
# ARCHIVE CREATION
# ==================================================

function Compress-RemovedFiles {
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [object[]]$Entries,
        [Parameter(Mandatory)]
        [string]$Path
    )
    $stream = [IO.File]::Open(
        $Path,
        [IO.FileMode]::CreateNew,
        [IO.FileAccess]::Write,
        [IO.FileShare]::None
    )
    try {
        $zip = New-Object IO.Compression.ZipArchive(
            $stream,
            [IO.Compression.ZipArchiveMode]::Create,
            $true
        )
        try {
            foreach ($entry in $Entries) {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $zip,
                    $entry.Path,
                    $entry.EntryName,
                    [IO.Compression.CompressionLevel]::Optimal
                )
            }
        }
        finally {
            $zip.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }
    return Get-Item -LiteralPath $Path -ErrorAction Stop
}


# ==================================================
# ARCHIVE VERIFICATION
# ==================================================

function Test-ArchiveContents {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [object[]]$Entries
    )
    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        if ($zip.Entries.Count -ne $Entries.Count) {
            throw 'Archive entry count mismatch.'
        }
        foreach ($expected in $Entries) {
            $entry = $zip.GetEntry($expected.EntryName)
            if ($null -eq $entry) {
                throw "Missing archive entry: $($expected.EntryName)"
            }
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $inputStream = $entry.Open()
                try {
                    $hash = [BitConverter]::ToString(
                        $sha.ComputeHash($inputStream)
                    ).Replace('-', '')
                }
                finally {
                    $inputStream.Dispose()
                }
            }
            finally {
                $sha.Dispose()
            }
            if ($hash -ne $expected.Hash) {
                throw "Archive verification failed: $($expected.EntryName)"
            }
        }
    }
    finally {
        $zip.Dispose()
    }
    return $true
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Get-ArchivePath'
    'Get-ArchiveEntries'
    'Compress-RemovedFiles'
    'Test-ArchiveContents'
)