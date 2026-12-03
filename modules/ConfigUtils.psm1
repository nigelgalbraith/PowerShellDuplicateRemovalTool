function Import-JsonFile($Path) {
    Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Import-Configuration($Path) {
    (Import-JsonFile $Path).duplicate_keys
}

function Export-Configuration($Path, $Settings) {
    $json = @{ duplicate_keys = $Settings } | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

Export-ModuleMember -Function Import-JsonFile, Import-Configuration, Export-Configuration
