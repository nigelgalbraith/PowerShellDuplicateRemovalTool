#requires -Version 5.1

# ==================================================
# CONTROL PROPERTIES
# ==================================================

function Set-ControlProperties {
    param(
        [Parameter(Mandatory)]
        [object]$Control,
        [object]$Properties
    )
    if ($null -eq $Properties) {
        return
    }
    foreach ($property in $Properties.PSObject.Properties) {
        $value = $property.Value
        if ($property.Name -in @('BackColor', 'ForeColor')) {
            $value = [Drawing.ColorTranslator]::FromHtml([string]$value)
        }
        $Control.($property.Name) = $value
    }
}


# ==================================================
# FORM CREATION
# ==================================================

function New-ApplicationForm {
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Settings
    )
    $form = New-Object Windows.Forms.Form
    $form.Text = $Settings.title
    $form.ClientSize = New-Object Drawing.Size(
        [int]$Settings.width,
        [int]$Settings.height
    )
    $form.Font = New-Object Drawing.Font(
        $Settings.font,
        [single]$Settings.font_size
    )
    $form.AutoScaleMode = 'Font'
    return $form
}


# ==================================================
# CONTROL CREATION
# ==================================================

function Initialize-Controls {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.Form]$Form,
        [Parameter(Mandatory)]
        [object[]]$Definitions
    )
    $controls = @{}
    $Form.SuspendLayout()
    try {
        foreach ($definition in $Definitions) {
            $control = New-Object "Windows.Forms.$($definition.type)"
            $control.Name = $definition.name
            $control.Text = $definition.text
            $control.Anchor = 'Top, Left'
            $Form.Controls.Add($control)
            $controls.Add($definition.name, $control)
        }
    }
    finally {
        $Form.ResumeLayout($false)
    }
    return $controls
}


# ==================================================
# DYNAMIC LAYOUT
# ==================================================

function Get-ControlBounds {
    param(
        [Parameter(Mandatory)]
        [System.Drawing.Size]$ClientSize,
        [Parameter(Mandatory)]
        [PSCustomObject]$Definition
    )
    $x = [double]$Definition.x_percent
    $y = [double]$Definition.y_percent
    $width = [double]$Definition.width_percent
    $height = [double]$Definition.height_percent
    if ($x -lt 0 -or $y -lt 0 -or
        $width -le 0 -or $height -le 0 -or
        ($x + $width) -gt 100 -or
        ($y + $height) -gt 100) {
        throw "Invalid layout percentages: $($Definition.name)"
    }
    $left = [int][Math]::Round($ClientSize.Width * $x / 100)
    $top = [int][Math]::Round($ClientSize.Height * $y / 100)
    $right = [int][Math]::Round($ClientSize.Width * ($x + $width) / 100)
    $bottom = [int][Math]::Round($ClientSize.Height * ($y + $height) / 100)
    return New-Object Drawing.Rectangle(
        $left,
        $top,
        ($right - $left),
        ($bottom - $top)
    )
}


function Set-ControlBounds {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.Control]$Control,
        [Parameter(Mandatory)]
        [System.Drawing.Rectangle]$Bounds
    )
    $Control.Bounds = $Bounds
}


# ==================================================
# DIRECTORY SELECTION
# ==================================================

function Select-Directory {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.Form]$Owner,
        [AllowEmptyString()]
        [string]$Initial
    )
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    try {
        if ($Initial -and (Test-Path -LiteralPath $Initial -PathType Container)) {
            $dialog.SelectedPath = $Initial
        }
        if ($dialog.ShowDialog($Owner) -eq [Windows.Forms.DialogResult]::OK) {
            return $dialog.SelectedPath
        }
    }
    finally {
        $dialog.Dispose()
    }
}


# ==================================================
# FILE SELECTION
# ==================================================

function Select-File {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.Form]$Owner,
        [AllowEmptyString()]
        [string]$Initial,
        [Parameter(Mandatory)]
        [PSCustomObject]$Settings
    )
    $dialog = New-Object Windows.Forms.SaveFileDialog
    try {
        foreach ($property in $Settings.PSObject.Properties) {
            $dialog.($property.Name) = $property.Value
        }
        if ($Initial) {
            $dialog.FileName = [IO.Path]::GetFileName($Initial)
            $directory = [IO.Path]::GetDirectoryName($Initial)
            if ($directory -and [IO.Directory]::Exists($directory)) {
                $dialog.InitialDirectory = $directory
            }
        }
        if ($dialog.ShowDialog($Owner) -eq [Windows.Forms.DialogResult]::OK) {
            return $dialog.FileName
        }
    }
    finally {
        $dialog.Dispose()
    }
}


# ==================================================
# CONFIRMATION DIALOG
# ==================================================

function Show-Confirmation {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.Form]$Owner,
        [Parameter(Mandatory)]
        [string]$Message,
        [Parameter(Mandatory)]
        [string]$Title
    )
    $response = [Windows.Forms.MessageBox]::Show(
        $Owner,
        $Message,
        $Title,
        [Windows.Forms.MessageBoxButtons]::YesNo,
        [Windows.Forms.MessageBoxIcon]::Warning
    )
    return ($response -eq [Windows.Forms.DialogResult]::Yes)
}


# ==================================================
# ERROR DIALOG
# ==================================================

function Show-Error {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.Form]$Owner,
        [Parameter(Mandatory)]
        [string]$Message,
        [Parameter(Mandatory)]
        [string]$Title
    )
    [void][Windows.Forms.MessageBox]::Show(
        $Owner,
        $Message,
        $Title,
        [Windows.Forms.MessageBoxButtons]::OK,
        [Windows.Forms.MessageBoxIcon]::Error
    )
}


# ==================================================
# PROGRESS DISPLAY
# ==================================================

function Get-ProgressValue {
    param(
        [Parameter(Mandatory)]
        [long]$Done,
        [Parameter(Mandatory)]
        [long]$Total,
        [Parameter(Mandatory)]
        [int]$Maximum
    )
    if ($Total -le 0) {
        return 0
    }
    $value = [Math]::Round($Maximum * [double]$Done / $Total)
    return [int][Math]::Max(
        0,
        [Math]::Min($Maximum, $value)
    )
}


function Set-ProgressDisplay {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.ProgressBar]$ProgressBar,
        [Parameter(Mandatory)]
        [int]$Value
    )
    $ProgressBar.Value = $Value
    $ProgressBar.Refresh()
}


# ==================================================
# CONTROL STATE
# ==================================================

function Set-ControlsEnabled {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Windows.Forms.Control[]]$Controls,
        [Parameter(Mandatory)]
        [bool]$Enabled
    )
    foreach ($control in $Controls) {
        $control.Enabled = $Enabled
    }
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Set-ControlProperties'
    'New-ApplicationForm'
    'Initialize-Controls'
    'Get-ControlBounds'
    'Set-ControlBounds'
    'Select-Directory'
    'Select-File'
    'Show-Confirmation'
    'Show-Error'
    'Get-ProgressValue'
    'Set-ProgressDisplay'
    'Set-ControlsEnabled'
)