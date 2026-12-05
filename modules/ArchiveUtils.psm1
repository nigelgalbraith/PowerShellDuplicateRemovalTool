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
# ARCHIVE FILE DISCOVERY
# ==================================================

function Get-ArchiveFileEntries {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $archivePath = [IO.Path]::GetFullPath($Path)
    $names = @{}
    $zip = [IO.Compression.ZipFile]::OpenRead($archivePath)
    try {
        foreach ($entry in $zip.Entries) {
            $entryName = $entry.FullName.Replace('\', '/')
            if ([string]::IsNullOrWhiteSpace($entryName)) {
                throw 'Archive contains an empty entry name.'
            }
            if ($entryName.EndsWith('/')) {
                continue
            }
            if ($entryName.StartsWith('/') -or
                $entryName -match ':') {
                throw "Invalid archive entry path: $entryName"
            }
            foreach ($segment in $entryName.Split('/')) {
                if ([string]::IsNullOrWhiteSpace($segment) -or
                    $segment -in @('.', '..') -or
                    $segment.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
                    $segment.TrimEnd('.') -ne $segment -or
                    $segment.TrimEnd() -ne $segment -or
                    $segment -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') {
                    throw "Unsafe archive entry path: $entryName"
                }
            }
            if ($names.ContainsKey($entryName)) {
                throw "Duplicate archive entry: $entryName"
            }
            $names[$entryName] = $true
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
            [PSCustomObject]@{
                ArchivePath = $archivePath
                EntryName = $entry.FullName
                RelativePath = $entryName.Replace('/', '\')
                Hash = $hash
                Size = [long]$entry.Length
            }
        }
    }
    finally {
        $zip.Dispose()
    }
}


# ==================================================
# ARCHIVE FILE EXTRACTION
# ==================================================

function Export-ArchiveFile {
    param(
        [Parameter(Mandatory)]
        [string]$ArchivePath,
        [Parameter(Mandatory)]
        [string]$EntryName,
        [Parameter(Mandatory)]
        [string]$Destination,
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Fa-f0-9]{64}$')]
        [string]$Hash
    )
    $target = [IO.Path]::GetFullPath($Destination)
    $parent = [IO.Path]::GetDirectoryName($target)
    if (-not [IO.Directory]::Exists($parent)) {
        throw "Extraction directory does not exist: $parent"
    }
    if (Test-Path -LiteralPath $target -ErrorAction Stop) {
        throw "Extraction destination already exists: $target"
    }
    $temporaryPath = Join-Path $parent (
        [guid]::NewGuid().ToString('N') + '.tmp'
    )
    $temporaryCreated = $false
    $zip = [IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $matches = @(
            $zip.Entries |
                Where-Object {
                    $_.FullName -ceq $EntryName
                }
        )
        if ($matches.Count -ne 1) {
            throw "Missing or ambiguous archive entry: $EntryName"
        }
        $entry = $matches[0]
        if ($entry.FullName.EndsWith('/') -or
            $entry.FullName.EndsWith('\')) {
            throw "Cannot extract a directory as a file: $EntryName"
        }
        $outputStream = [IO.File]::Open(
            $temporaryPath,
            [IO.FileMode]::CreateNew,
            [IO.FileAccess]::Write,
            [IO.FileShare]::None
        )
        $temporaryCreated = $true
        try {
            $inputStream = $entry.Open()
            try {
                $inputStream.CopyTo($outputStream)
            }
            finally {
                $inputStream.Dispose()
            }
        }
        finally {
            $outputStream.Dispose()
        }
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $verificationStream = [IO.File]::OpenRead($temporaryPath)
            try {
                $actualHash = [BitConverter]::ToString(
                    $sha.ComputeHash($verificationStream)
                ).Replace('-', '')
            }
            finally {
                $verificationStream.Dispose()
            }
        }
        finally {
            $sha.Dispose()
        }
        if ($actualHash -ne $Hash) {
            throw "Extracted file verification failed: $EntryName"
        }
        [IO.File]::SetLastWriteTime(
            $temporaryPath,
            $entry.LastWriteTime.LocalDateTime
        )
        [IO.File]::Move($temporaryPath, $target)
        $temporaryCreated = $false
        return [PSCustomObject]@{
            Path = $target
            ArchivePath = $ArchivePath
            EntryName = $EntryName
            Hash = $actualHash
            Size = [long]$entry.Length
        }
    }
    finally {
        $zip.Dispose()
        if ($temporaryCreated -and
            [IO.File]::Exists($temporaryPath)) {
            [IO.File]::Delete($temporaryPath)
        }
    }
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Get-ArchivePath'
    'Get-ArchiveEntries'
    'Compress-RemovedFiles'
    'Test-ArchiveContents'
    'Get-ArchiveFileEntries'
    'Export-ArchiveFile'
)