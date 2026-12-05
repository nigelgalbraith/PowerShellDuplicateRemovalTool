#requires -Version 5.1

# ==================================================
# LOG FILE PATH VALIDATION
# ==================================================

function Test-LogFilePath {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Path,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$ExcludedDirectories,
        [Parameter(Mandatory)]
        [string]$Extension
    )
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'Select a log file.'
    }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    if ($Path -match '^~[\\/]') {
        $Path = Join-Path $HOME $Path.Substring(2)
    }
    if ($Path -notmatch '^(?:[a-zA-Z]:[\\/]|\\\\)') {
        throw 'Use an absolute log file path.'
    }
    $full = [IO.Path]::GetFullPath($Path)
    if ([IO.Path]::GetExtension($full) -ne $Extension) {
        throw "Log file must have the $Extension extension."
    }
    foreach ($directory in $ExcludedDirectories) {
        $prefix = $directory.TrimEnd('\', '/') + '\'
        if ($full -eq $directory -or
            $full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Log file must be outside the source and removed-files directories.'
        }
    }
    if ([IO.Directory]::Exists($full)) {
        throw 'Log path is a directory.'
    }
    return $full
}


# ==================================================
# LOG FILE INITIALISATION
# ==================================================

function Open-LogFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    $directory = [IO.Path]::GetDirectoryName($Path)
    [void][IO.Directory]::CreateDirectory($directory)
    $stream = [IO.File]::Open(
        $Path,
        [IO.FileMode]::Append,
        [IO.FileAccess]::Write,
        [IO.FileShare]::Read
    )
    try {
        $encoding = New-Object System.Text.UTF8Encoding($false)
        $writer = New-Object IO.StreamWriter($stream, $encoding)
        $writer.AutoFlush = $true
        return $writer
    }
    catch {
        $stream.Dispose()
        throw
    }
}


# ==================================================
# LOG MESSAGE FORMATTING
# ==================================================

function Format-LogMessage {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Message,
        [Parameter(Mandatory)]
        [string]$TimestampFormat
    )
    return '[{0}] {1}' -f (Get-Date -Format $TimestampFormat), $Message
}


# ==================================================
# LOG FILE WRITING
# ==================================================

function Write-LogMessage {
    param(
        [Parameter(Mandatory)]
        [System.IO.StreamWriter]$Writer,
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Message
    )
    $Writer.WriteLine($Message)
}


# ==================================================
# LOG FILE CLEANUP
# ==================================================

function Close-LogFile {
    param(
        [Parameter(Mandatory)]
        [System.IO.StreamWriter]$Writer
    )
    $Writer.Dispose()
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Test-LogFilePath'
    'Open-LogFile'
    'Format-LogMessage'
    'Write-LogMessage'
    'Close-LogFile'
)