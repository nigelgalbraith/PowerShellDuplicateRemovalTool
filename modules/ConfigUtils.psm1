#requires -Version 5.1

# ==================================================
# JSON READING
# ==================================================

function Import-JsonFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop |
        ConvertFrom-Json -ErrorAction Stop
}


# ==================================================
# JSON WRITING
# ==================================================

function Export-JsonFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [object]$Data,
        [int]$Depth = 10
    )
    $json = $Data | ConvertTo-Json -Depth $Depth -ErrorAction Stop
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json, $encoding)
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Import-JsonFile'
    'Export-JsonFile'
)