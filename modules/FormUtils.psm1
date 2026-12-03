function Set-ControlProperties($Control, $Properties) {
    if ($null -eq $Properties) { return }
    foreach ($property in $Properties.PSObject.Properties) {
        $Control.($property.Name) = $property.Value
    }
}

function New-ApplicationForm($Settings) {
    $form = New-Object Windows.Forms.Form
    $form.Text = $Settings.title
    $form.ClientSize = New-Object Drawing.Size([int]$Settings.width, [int]$Settings.height)
    $form.Font = New-Object Drawing.Font($Settings.font, [single]$Settings.font_size)
    Set-ControlProperties $form $Settings.properties
    return $form
}

function Initialize-Controls($Form, $Definitions) {
    $controls = @{}
    foreach ($definition in $Definitions) {
        $control = New-Object "Windows.Forms.$($definition.type)"
        $control.Name = $definition.name
        $control.Text = $definition.text
        Set-ControlProperties $control $definition.properties
        $control.SetBounds($definition.x, $definition.y, $definition.width, $definition.height)
        $Form.Controls.Add($control)
        $controls.Add($definition.name, $control)
    }
    return $controls
}

function Select-Directory($Owner, $Initial) {
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    try {
        if ($Initial -and (Test-Path -LiteralPath $Initial -PathType Container)) {
            $dialog.SelectedPath = $Initial
        }
        if ($dialog.ShowDialog($Owner) -eq 'OK') {
            return $dialog.SelectedPath
        }
    } finally {
        $dialog.Dispose()
    }
}

function Show-Confirmation($Owner, $Message, $Title) {
    return [Windows.Forms.MessageBox]::Show($Owner, $Message, $Title, 'YesNo', 'Warning') -eq 'Yes'
}

function Show-Error($Owner, $Message, $Title) {
    [void][Windows.Forms.MessageBox]::Show($Owner, $Message, $Title, 'OK', 'Error')
}

function Select-File($Owner, $Initial, $Settings) {
    $dialog = New-Object Windows.Forms.SaveFileDialog
    try {
        Set-ControlProperties $dialog $Settings
        if ($Initial) {
            $dialog.FileName = [IO.Path]::GetFileName($Initial)
            $directory = [IO.Path]::GetDirectoryName($Initial)
            if ($directory -and [IO.Directory]::Exists($directory)) { $dialog.InitialDirectory = $directory }
        }
        if ($dialog.ShowDialog($Owner) -eq 'OK') { return $dialog.FileName }
    } finally {
        $dialog.Dispose()
    }
}

function New-ProgressCallback($ProgressBar, $Status) {
    return ({
        param($Done, $Total)
        if ($Total -gt 0) {
            $ProgressBar.Value = [int][Math]::Min($ProgressBar.Maximum, $ProgressBar.Maximum * $Done / $Total)
        }
        $Status.Text = "$Done / $Total files"
        [Windows.Forms.Application]::DoEvents()
    }).GetNewClosure()
}

function Set-ControlsEnabled($Controls, [bool]$Enabled) {
    foreach ($control in $Controls) {
        $control.Enabled = $Enabled
    }
}

Export-ModuleMember -Function New-ApplicationForm, Initialize-Controls, Select-Directory, Show-Confirmation, Show-Error, Select-File, New-ProgressCallback, Set-ControlsEnabled
