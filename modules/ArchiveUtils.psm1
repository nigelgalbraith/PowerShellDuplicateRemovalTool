Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Compress-RemovedFiles($Files, $Destination, $Name, [scriptblock]$Log) {
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $Name.TrimEnd('.') -ne $Name -or $Name.Trim() -ne $Name) { throw 'Invalid archive name.' }
    if ($Name.EndsWith('.zip',[StringComparison]::OrdinalIgnoreCase)) { $Name = $Name.Substring(0,$Name.Length-4) }
    if (!$Name) { throw 'Invalid archive name.' }
    $path = Join-Path $Destination ($Name+'.zip')
    if (Test-Path -LiteralPath $path) { $path = Join-Path $Destination ($Name+'_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')+'_'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.zip') }
    $stream = [IO.File]::Open($path,[IO.FileMode]::CreateNew)
    try {
        $zip = New-Object IO.Compression.ZipArchive($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
        try {
            foreach ($file in $Files) {
                $relative = $file.Path.Substring($Destination.Length+1).Replace('\','/')
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$file.Path,$relative,[IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
        } finally { $zip.Dispose() }
    } finally { $stream.Dispose() }
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try {
        if ($zip.Entries.Count -ne $Files.Count) { throw 'Archive entry count mismatch.' }
        foreach ($file in $Files) {
            $relative = $file.Path.Substring($Destination.Length+1).Replace('\','/')
            $entry = $zip.GetEntry($relative)
            if (!$entry) { throw "Missing archive entry: $relative" }
            $sha = [Security.Cryptography.SHA256]::Create()
            $inputStream = $entry.Open()
            try { $hash = [BitConverter]::ToString($sha.ComputeHash($inputStream)).Replace('-','') } finally { $inputStream.Dispose(); $sha.Dispose() }
            if ($hash -ne $file.Hash) { throw "Archive verification failed: $relative" }
        }
        & $Log "Verified archive: $path"
        foreach ($file in $Files) {
            if ((Get-FileHash -LiteralPath $file.Path -Algorithm SHA256 -ErrorAction Stop).Hash -ne $file.Hash) { throw "Moved file changed: $($file.Path)" }
            Remove-Item -LiteralPath $file.Path -Force -ErrorAction Stop
            & $Log "Cleaned up verified archived file: $($file.Path)"
        }
    } finally { $zip.Dispose() }
    & $Log 'Verified archived copies cleaned up.'
}
Export-ModuleMember -Function Compress-RemovedFiles
