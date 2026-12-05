#requires -Version 5.1

# ==================================================
# RESTORE PATH CONSTRUCTION
# ==================================================

function Get-RestoreRelativePath {
    param(
        [Parameter(Mandatory)]
        [string]$Root,
        [Parameter(Mandatory)]
        [string]$Path
    )
    $rootPath = [IO.Path]::GetFullPath($Root).TrimEnd('\','/')
    $fullPath = [IO.Path]::GetFullPath($Path)
    $prefix = $rootPath + '\'
    if (-not $fullPath.StartsWith(
        $prefix,
        [StringComparison]::OrdinalIgnoreCase
    )) {
        throw "File is outside the restore root: $fullPath"
    }
    return $fullPath.Substring($prefix.Length)
}


function Get-RestoreTargetPath {
    param(
        [Parameter(Mandatory)]
        [string]$Root,
        [Parameter(Mandatory)]
        [string]$RelativePath
    )
    $rootPath = [IO.Path]::GetFullPath($Root).TrimEnd('\','/')
    $relative = $RelativePath.Replace('/', '\')
    if ([string]::IsNullOrWhiteSpace($relative) -or
        [IO.Path]::IsPathRooted($relative) -or
        $relative.Contains(':')) {
        throw "Invalid relative restore path: $RelativePath"
    }
    foreach ($segment in $relative.Split('\')) {
        if ([string]::IsNullOrWhiteSpace($segment) -or
            $segment -in @('.', '..') -or
            $segment.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
            $segment.TrimEnd('.') -ne $segment -or
            $segment.TrimEnd() -ne $segment -or
            $segment -match '^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]|CONIN\$|CONOUT\$)(\.|$)') {
            throw "Unsafe restore path: $RelativePath"
        }
    }
    $target = [IO.Path]::GetFullPath(
        (Join-Path $rootPath $relative)
    )
    if (-not $target.StartsWith(
        $rootPath + '\',
        [StringComparison]::OrdinalIgnoreCase
    )) {
        throw "Restore path escapes the source directory: $target"
    }
    return $target
}


# ==================================================
# RESTORE PATH SAFETY
# ==================================================

function Assert-RestorePath {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        if (Test-Path -LiteralPath $current -ErrorAction Stop) {
            $item = Get-Item `
                -LiteralPath $current `
                -Force `
                -ErrorAction Stop
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Linked restore path not allowed: $current"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ($parent -eq $current) {
            break
        }
        $current = $parent
    }
}


# ==================================================
# RESTORE MANIFEST PATH
# ==================================================

function New-RestoreManifestPath {
    param(
        [Parameter(Mandatory)]
        [string]$Directory
    )
    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
    $identifier = [guid]::NewGuid().ToString('N')
    $filename = 'RestoreManifest_{0}_{1}.json' -f $timestamp, $identifier
    return Join-Path $Directory $filename
}


# ==================================================
# RESTORE MANIFEST RECORD
# ==================================================

function New-RestoreManifestEntry {
    param(
        [Parameter(Mandatory)]
        [string]$OriginalPath,
        [Parameter(Mandatory)]
        [string]$StoredPath,
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Fa-f0-9]{64}$')]
        [string]$Hash,
        [Parameter(Mandatory)]
        [ValidateRange(0, [long]::MaxValue)]
        [long]$Size,
        [Parameter(Mandatory)]
        [ValidateSet('File', 'Archive')]
        [string]$StorageType,
        [AllowEmptyString()]
        [string]$ArchiveEntry = ''
    )
    if ($StorageType -eq 'Archive' -and
        [string]::IsNullOrWhiteSpace($ArchiveEntry)) {
        throw 'Archive entry name is required.'
    }
    if ($StorageType -eq 'File' -and $ArchiveEntry) {
        throw 'Uncompressed files cannot have an archive entry name.'
    }
    return [PSCustomObject]@{
        OriginalPath = [IO.Path]::GetFullPath($OriginalPath)
        StoredPath = [IO.Path]::GetFullPath($StoredPath)
        Hash = $Hash.ToUpperInvariant()
        Size = $Size
        StorageType = $StorageType
        ArchiveEntry = $ArchiveEntry
    }
}


# ==================================================
# RESTORE MANIFEST CONSTRUCTION
# ==================================================

function New-RestoreManifest {
    param(
        [Parameter(Mandatory)]
        [string]$Source,
        [Parameter(Mandatory)]
        [string]$Destination,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Entries
    )
    return [PSCustomObject]@{
        Version = 1
        Created = [DateTime]::UtcNow.ToString('o')
        Source = [IO.Path]::GetFullPath($Source).TrimEnd('\','/')
        Destination = [IO.Path]::GetFullPath($Destination).TrimEnd('\','/')
        Entries = @($Entries)
    }
}


# ==================================================
# RESTORE MANIFEST SAVING
# ==================================================

function Save-RestoreManifest {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [object]$Manifest
    )
    $fullPath = [IO.Path]::GetFullPath($Path)
    $parent = [IO.Path]::GetDirectoryName($fullPath)
    if (-not [IO.Directory]::Exists($parent)) {
        throw "Manifest directory does not exist: $parent"
    }
    $temporaryPath = Join-Path $parent (
        [guid]::NewGuid().ToString('N') + '.tmp'
    )
    $temporaryCreated = $false
    try {
        $json = $Manifest | ConvertTo-Json -Depth 10 -ErrorAction Stop
        $encoding = New-Object System.Text.UTF8Encoding($false)
        $stream = [IO.File]::Open(
            $temporaryPath,
            [IO.FileMode]::CreateNew,
            [IO.FileAccess]::Write,
            [IO.FileShare]::None
        )
        $temporaryCreated = $true
        try {
            $bytes = $encoding.GetBytes($json)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush($true)
        }
        finally {
            $stream.Dispose()
        }
        if ([IO.File]::Exists($fullPath)) {
            [IO.File]::Replace(
                $temporaryPath,
                $fullPath,
                [System.Management.Automation.Language.NullString]::Value
            )
        }
        else {
            [IO.File]::Move($temporaryPath, $fullPath)
        }
        $temporaryCreated = $false
        return Get-Item -LiteralPath $fullPath -ErrorAction Stop
    }
    finally {
        if ($temporaryCreated -and
            [IO.File]::Exists($temporaryPath)) {
            [IO.File]::Delete($temporaryPath)
        }
    }
}


# ==================================================
# RESTORE MANIFEST READING
# ==================================================

function Read-RestoreManifest {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    if (-not (Test-Path `
        -LiteralPath $Path `
        -PathType Leaf `
        -ErrorAction Stop)) {
        throw "Restore manifest does not exist: $Path"
    }
    return Get-Content `
        -LiteralPath $Path `
        -Raw `
        -Encoding UTF8 `
        -ErrorAction Stop |
        ConvertFrom-Json -ErrorAction Stop
}


# ==================================================
# RESTORE MANIFEST VALIDATION
# ==================================================

function Test-RestoreManifest {
    param(
        [Parameter(Mandatory)]
        [object]$Manifest,
        [Parameter(Mandatory)]
        [string]$Source,
        [Parameter(Mandatory)]
        [string]$Destination
    )
    if ($Manifest.Version -ne 1) {
        throw 'Unsupported restore manifest version.'
    }
    if ([string]::IsNullOrWhiteSpace($Manifest.Source) -or
        [string]::IsNullOrWhiteSpace($Manifest.Destination)) {
        throw 'Restore manifest contains invalid directory paths.'
    }
    $sourcePath = [IO.Path]::GetFullPath($Source).TrimEnd('\','/')
    $destinationPath = [IO.Path]::GetFullPath($Destination).TrimEnd('\','/')
    $manifestSource = [IO.Path]::GetFullPath(
        $Manifest.Source
    ).TrimEnd('\','/')
    $manifestDestination = [IO.Path]::GetFullPath(
        $Manifest.Destination
    ).TrimEnd('\','/')
    if ($manifestSource -ne $sourcePath) {
        throw 'Restore manifest belongs to another source directory.'
    }
    if ($manifestDestination -ne $destinationPath) {
        throw 'Restore manifest belongs to another destination directory.'
    }
    if ($null -eq $Manifest.PSObject.Properties['Entries'] -or
        $Manifest.Entries -isnot [array]) {
        throw 'Invalid restore manifest entries.'
    }
    $originalPaths = @{}
    $storedEntries = @{}
    foreach ($entry in $Manifest.Entries) {
        if ($null -eq $entry) {
            throw 'Restore manifest contains a null entry.'
        }
        if ([string]::IsNullOrWhiteSpace($entry.OriginalPath) -or
            [string]::IsNullOrWhiteSpace($entry.StoredPath)) {
            throw 'Restore manifest contains an invalid file path.'
        }
        if (-not [IO.Path]::IsPathRooted($entry.OriginalPath) -or
            -not [IO.Path]::IsPathRooted($entry.StoredPath)) {
            throw 'Restore manifest requires absolute file paths.'
        }
        $originalPath = [IO.Path]::GetFullPath($entry.OriginalPath)
        $storedPath = [IO.Path]::GetFullPath($entry.StoredPath)
        if (-not $originalPath.StartsWith(
            $sourcePath + '\',
            [StringComparison]::OrdinalIgnoreCase
        )) {
            throw "Original path is outside the source directory: $originalPath"
        }
        if (-not $storedPath.StartsWith(
            $destinationPath + '\',
            [StringComparison]::OrdinalIgnoreCase
        )) {
            throw "Stored path is outside the destination directory: $storedPath"
        }
        if ($entry.Hash -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Invalid restore hash: $originalPath"
        }
        if ($null -eq $entry.Size -or
            $entry.Size -lt 0 -or
            $entry.Size -isnot [ValueType]) {
            throw "Invalid restore size: $originalPath"
        }
        if ($entry.StorageType -notin @('File', 'Archive')) {
            throw "Invalid restore storage type: $originalPath"
        }
        if ($entry.StorageType -eq 'Archive') {
            if ([string]::IsNullOrWhiteSpace($entry.ArchiveEntry)) {
                throw "Missing archive entry: $originalPath"
            }
            if ([IO.Path]::GetExtension($storedPath) -ne '.zip') {
                throw "Invalid restore archive: $storedPath"
            }
            $storageKey = $storedPath + '|' + $entry.ArchiveEntry
        }
        else {
            if ($entry.ArchiveEntry) {
                throw "Unexpected archive entry: $originalPath"
            }
            $storageKey = $storedPath
        }
        if ($originalPaths.ContainsKey($originalPath)) {
            throw "Repeated original restore path: $originalPath"
        }
        if ($storedEntries.ContainsKey($storageKey)) {
            throw "Repeated stored restore entry: $storageKey"
        }
        $originalPaths[$originalPath] = $true
        $storedEntries[$storageKey] = $true
    }
    return $true
}


# ==================================================
# RESTORE MANIFEST DISCOVERY
# ==================================================

function Get-RestoreManifests {
    param(
        [Parameter(Mandatory)]
        [string]$Directory
    )
    Get-ChildItem `
        -LiteralPath $Directory `
        -Filter 'RestoreManifest_*.json' `
        -File `
        -Force `
        -ErrorAction Stop |
        Where-Object {
            -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
        } |
        Sort-Object LastWriteTimeUtc -Descending
}


# ==================================================
# RESTORE CONFLICT DETECTION
# ==================================================

function Get-RestoreFileStatus {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Fa-f0-9]{64}$')]
        [string]$Hash
    )
    if (-not (Test-Path -LiteralPath $Path -ErrorAction Stop)) {
        return 'Ready'
    }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -or
        ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        return 'Conflict'
    }
    $actualHash = (
        Get-FileHash `
            -LiteralPath $Path `
            -Algorithm SHA256 `
            -ErrorAction Stop
    ).Hash
    if ($actualHash -eq $Hash) {
        return 'Identical'
    }
    return 'Conflict'
}


# ==================================================
# RESTORE DIRECTORY CREATION
# ==================================================

function Initialize-RestoreDirectory {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $directory = [IO.Directory]::CreateDirectory($Path)
    return $directory.FullName
}


# ==================================================
# VERIFIED FILE RESTORATION
# ==================================================

function Copy-RestoreFile {
    param(
        [Parameter(Mandatory)]
        [string]$Source,
        [Parameter(Mandatory)]
        [string]$Destination,
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Fa-f0-9]{64}$')]
        [string]$Hash
    )
    $sourcePath = [IO.Path]::GetFullPath($Source)
    $target = [IO.Path]::GetFullPath($Destination)
    if ($sourcePath -eq $target) {
        throw 'Restore source and destination cannot be identical.'
    }
    if (-not [IO.File]::Exists($sourcePath)) {
        throw "Backup file does not exist: $sourcePath"
    }
    if (Test-Path -LiteralPath $target -ErrorAction Stop) {
        throw "Restore destination already exists: $target"
    }
    $parent = [IO.Path]::GetDirectoryName($target)
    if (-not [IO.Directory]::Exists($parent)) {
        throw "Restore directory does not exist: $parent"
    }
    $temporaryPath = Join-Path $parent (
        [guid]::NewGuid().ToString('N') + '.tmp'
    )
    $temporaryCreated = $false
    try {
        $inputStream = [IO.File]::Open(
            $sourcePath,
            [IO.FileMode]::Open,
            [IO.FileAccess]::Read,
            [IO.FileShare]::Read
        )
        try {
            $outputStream = [IO.File]::Open(
                $temporaryPath,
                [IO.FileMode]::CreateNew,
                [IO.FileAccess]::Write,
                [IO.FileShare]::None
            )
            $temporaryCreated = $true
            try {
                $inputStream.CopyTo($outputStream)
                $outputStream.Flush($true)
            }
            finally {
                $outputStream.Dispose()
            }
            $actualHash = (
                Get-FileHash `
                    -LiteralPath $temporaryPath `
                    -Algorithm SHA256 `
                    -ErrorAction Stop
            ).Hash
            if ($actualHash -ne $Hash) {
                throw "Restored file verification failed: $sourcePath"
            }
            $size = $inputStream.Length
            [IO.File]::SetCreationTimeUtc(
                $temporaryPath,
                [IO.File]::GetCreationTimeUtc($sourcePath)
            )
            [IO.File]::SetLastWriteTimeUtc(
                $temporaryPath,
                [IO.File]::GetLastWriteTimeUtc($sourcePath)
            )
            [IO.File]::Move($temporaryPath, $target)
            $temporaryCreated = $false
            return [PSCustomObject]@{
                Path = $target
                StoredPath = $sourcePath
                Hash = $actualHash
                Size = $size
            }
        }
        finally {
            $inputStream.Dispose()
        }
    }
    finally {
        if ($temporaryCreated -and
            [IO.File]::Exists($temporaryPath)) {
            [IO.File]::Delete($temporaryPath)
        }
    }
}


# ==================================================
# RESTORE STATISTICS
# ==================================================

function Get-RestoreStatistics {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Entries
    )
    $ready = 0
    $identical = 0
    $conflicts = 0
    $missing = 0
    $bytes = [long]0
    foreach ($entry in $Entries) {
        switch ($entry.Status) {
            'Ready' {
                $ready++
                $bytes += [long]$entry.Size
            }
            'Identical' {
                $identical++
            }
            'Conflict' {
                $conflicts++
            }
            'Missing' {
                $missing++
            }
            default {
                throw "Unknown restore status: $($entry.Status)"
            }
        }
    }
    return [PSCustomObject]@{
        TotalCount = $Entries.Count
        ReadyCount = $ready
        IdenticalCount = $identical
        ConflictCount = $conflicts
        MissingCount = $missing
        RestoreBytes = $bytes
    }
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Get-RestoreRelativePath'
    'Get-RestoreTargetPath'
    'Assert-RestorePath'
    'New-RestoreManifestPath'
    'New-RestoreManifestEntry'
    'New-RestoreManifest'
    'Save-RestoreManifest'
    'Read-RestoreManifest'
    'Test-RestoreManifest'
    'Get-RestoreManifests'
    'Get-RestoreFileStatus'
    'Initialize-RestoreDirectory'
    'Copy-RestoreFile'
    'Get-RestoreStatistics'
)