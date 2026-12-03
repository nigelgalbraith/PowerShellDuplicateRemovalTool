function Test-LogFilePath([string]$Path, $ExcludedDirectories, [string]$Extension) {
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'Select a log file.' }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    if ($Path -match '^~[\\/]') { $Path = Join-Path $HOME $Path.Substring(2) }
    if ($Path -notmatch '^(?:[a-zA-Z]:[\\/]|\\\\)') { throw 'Use an absolute log file path.' }
    $full = [IO.Path]::GetFullPath($Path)
    if ([IO.Path]::GetExtension($full) -ne $Extension) { throw "Log file must have the $Extension extension." }
    foreach ($directory in $ExcludedDirectories) {
        $prefix = $directory.TrimEnd('\','/') + '\'
        if ($full -eq $directory -or $full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Log file must be outside the source and removed-files directories.' }
    }
    $current = $full
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
            if ($item.LinkType) { throw "Linked log path not allowed: $current" }
        }
        $current = [IO.Path]::GetDirectoryName($current)
    }
    if ([IO.Directory]::Exists($full)) { throw 'Log path is a directory.' }
    return $full
}

function Open-LogFile($Path) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $writer = New-Object IO.StreamWriter($stream, (New-Object System.Text.UTF8Encoding($false)))
        $writer.AutoFlush = $true
        return $writer
    } catch {
        $stream.Dispose()
        throw
    }
}

function New-LogCallback($Control, $Writer, $TimestampFormat) {
    return ({
        param($Message)
        $ErrorActionPreference = 'Stop'
        $line = '[{0}] {1}' -f (Get-Date -Format $TimestampFormat), $Message
        $Control.AppendText("$line`r`n")
        $Writer.WriteLine($line)
        [Windows.Forms.Application]::DoEvents()
    }).GetNewClosure()
}

Export-ModuleMember -Function Test-LogFilePath, Open-LogFile, New-LogCallback
