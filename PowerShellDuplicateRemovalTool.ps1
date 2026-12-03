# Constants
$MODULE_DIRECTORY = Join-Path $PSScriptRoot 'modules'
$CONFIG_DIRECTORY = Join-Path $PSScriptRoot 'config'
$SETTINGS_FILE = Join-Path $CONFIG_DIRECTORY 'PowerShellDuplicateRemovalTool.json'
$FORM_FILE = Join-Path $CONFIG_DIRECTORY 'FormLayout.json'
$REVIEW_FORM_FILE = Join-Path $CONFIG_DIRECTORY 'ReviewFormLayout.json'
$MODULES = @('FileUtils', 'DuplicateUtils', 'ArchiveUtils', 'ConfigUtils', 'FormUtils', 'LoggingUtils', 'ReviewUtils')
$ASSEMBLIES = @('System.Windows.Forms', 'System.Drawing')
$JOB_CONTROLS = @('SourceDirectory', 'DestinationDirectory', 'BrowseSource', 'BrowseDestination', 'LogFile', 'BrowseLog', 'KeepOldest', 'KeepNewest', 'Compress', 'ArchiveName', 'Scan', 'Run', 'Save', 'Close')
$LOG_SETTINGS = @{
    Extension = '.log'
    TimestampFormat = 'yyyy-MM-dd HH:mm:ss.fff zzz'
    Dialog = [pscustomobject]@{
        Title = 'Select log file'
        Filter = 'Log files (*.log)|*.log'
        DefaultExt = 'log'
        AddExtension = $true
        OverwritePrompt = $false
        CheckPathExists = $true
    }
}
$MESSAGES = @{
    Confirmation = "Move {0} duplicate files to the selected destination?`n`nIdentical files may be required in different locations. Review the scan before continuing."
    Scanning = 'Scanning files...'
    Compressing = 'Compressing and verifying...'
    Cancelled = 'Cancelled; no files moved.'
    Completed = 'Completed successfully'
    Failed = 'Stopped with error; review log and destination.'
    Saved = 'Settings saved'
    ErrorTitle = 'Error'
    InvalidArchive = 'Invalid archive name.'
}

# Functions
function Initialize-Application($ModuleDirectory, $Modules, $Assemblies) {
    foreach ($assembly in $Assemblies) {
        Add-Type -AssemblyName $assembly
    }
    [Windows.Forms.Application]::EnableVisualStyles()
    foreach ($module in $Modules) {
        Import-Module (Join-Path $ModuleDirectory "$module.psm1") -Global -DisableNameChecking
    }
}

function Get-Settings($Controls) {
    return @{
        source_directory = $Controls.SourceDirectory.Text
        removed_files_directory = $Controls.DestinationDirectory.Text
        remove_latest_creation_date = $Controls.KeepOldest.Checked
        compress_removed_files = $Controls.Compress.Checked
        archive_name = $Controls.ArchiveName.Text
        log_file = $Controls.LogFile.Text
    }
}

function Set-Settings($Controls, $Settings) {
    $Controls.SourceDirectory.Text = [string]$Settings.source_directory
    $Controls.DestinationDirectory.Text = [string]$Settings.removed_files_directory
    $Controls.KeepOldest.Checked = [bool]$Settings.remove_latest_creation_date
    $Controls.KeepNewest.Checked = !$Controls.KeepOldest.Checked
    $Controls.Compress.Checked = [bool]$Settings.compress_removed_files
    $Controls.ArchiveName.Text = [string]$Settings.archive_name
    $Controls.LogFile.Text = [string]$Settings.log_file
    $Controls.ArchiveName.Enabled = $Controls.Compress.Checked
}

function Test-ArchiveName($Name, $Message) {
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $Name.Trim() -ne $Name -or $Name.EndsWith('.') -or $Name -eq '.zip') {
        throw $Message
    }
}

function Invoke-Job($Context, [bool]$Move) {
    if ($Context.Busy) { return }
    $Context.Busy = $true
    $controls = $Context.Controls
    $messages = $Context.Messages
    $log = $null
    $writer = $null
    $progress = $Context.Progress
    try {
        Set-ControlsEnabled $Context.JobControls $false
        $controls.Log.Clear()
        $controls.Progress.Value = $controls.Progress.Minimum
        $settings = Get-Settings $controls
        $paths = Test-DirectoryPaths $settings.source_directory $settings.removed_files_directory
        $logPath = Test-LogFilePath $settings.log_file @($paths.Source, $paths.Destination) $Context.LogSettings.Extension
        $writer = Open-LogFile $logPath
        $log = New-LogCallback $controls.Log $writer $Context.LogSettings.TimestampFormat
        $mode = if ($Move) { 'Run' } else { 'Find duplicates' }
        & $log "--- START: $mode ---"
        & $log "Source: $($paths.Source)"
        & $log "Destination: $($paths.Destination)"
        & $log "Keep oldest: $($settings.remove_latest_creation_date); compress: $($settings.compress_removed_files); archive: $($settings.archive_name)"
        if ($Move -and $settings.compress_removed_files) {
            Test-ArchiveName $settings.archive_name $messages.InvalidArchive
        }
        Export-Configuration $Context.SettingsFile $settings
        $controls.Status.Text = $messages.Scanning
        $duplicates = @(Find-DuplicateFiles $paths.Source $settings.remove_latest_creation_date $log $progress)
        & $log "[OK] Total duplicate files found: $($duplicates.Count)"
        if ($duplicates.Count -gt 0) {
            $controls.Status.Text = 'Review duplicate candidates...'
            $selected = @(Show-DuplicateReview $Context.Form $duplicates $Context.ReviewFormFile $Move)
        } else { $selected = @() }
        if ($Move -and $duplicates.Count -gt 0 -and $selected.Count -eq 0) {
            $controls.Status.Text = $messages.Cancelled
            & $log $messages.Cancelled
            return
        }
        if ($Move -and $selected.Count -gt 0) {
            $duplicates = @(Resolve-DuplicateSelection $duplicates $selected)
            & $log "Selected for movement: $($duplicates.Count)"
            if (!(Show-Confirmation $Context.Form ($messages.Confirmation -f $duplicates.Count) $Context.Form.Text)) {
                $controls.Status.Text = $messages.Cancelled
                & $log $messages.Cancelled
                return
            }
            $controls.Progress.Value = $controls.Progress.Minimum
            $moved = @(Move-DuplicateFiles $duplicates $paths.Source $paths.Destination $log $progress)
            & $log "[OK] Total duplicate files moved: $($moved.Count)"
            if ($settings.compress_removed_files -and $moved.Count -gt 0) {
                $controls.Status.Text = $messages.Compressing
                $Context.Form.Refresh()
                Compress-RemovedFiles $moved $paths.Destination $settings.archive_name $log
            }
        }
        $controls.Progress.Value = $controls.Progress.Maximum
        $controls.Status.Text = $messages.Completed
        & $log $messages.Completed
    } catch {
        $errorMessage = $_.Exception.Message
        try {
            if ($log) { & $log "[ERROR] $errorMessage" } else { $controls.Log.AppendText("[ERROR] $errorMessage`r`n") }
        } catch {
            $controls.Log.AppendText("[ERROR] Cannot write log: $($_.Exception.Message)`r`n")
        }
        $controls.Status.Text = $messages.Failed
        Show-Error $Context.Form $errorMessage $messages.ErrorTitle
    } finally {
        if ($writer) {
            try { $writer.Dispose() } catch {
                $controls.Status.Text = $messages.Failed
                Show-Error $Context.Form $_.Exception.Message $messages.ErrorTitle
            }
        }
        $Context.Busy = $false
        Set-ControlsEnabled $Context.JobControls $true
        $controls.ArchiveName.Enabled = $controls.Compress.Checked
    }
}

function Initialize-Events($Context) {
    $controls = $Context.Controls
    $Context.Form.Tag = $Context
    foreach ($control in $controls.Values) {
        $control.Tag = $Context
    }
    $controls.BrowseSource.Add_Click({
        param($sender, $eventArgs)
        $context = $sender.Tag
        $selected = Select-Directory $context.Form $context.Controls.SourceDirectory.Text
        if ($selected) { $context.Controls.SourceDirectory.Text = $selected }
    })
    $controls.BrowseDestination.Add_Click({
        param($sender, $eventArgs)
        $context = $sender.Tag
        $selected = Select-Directory $context.Form $context.Controls.DestinationDirectory.Text
        if ($selected) { $context.Controls.DestinationDirectory.Text = $selected }
    })
    $controls.BrowseLog.Add_Click({
        param($sender, $eventArgs)
        $context = $sender.Tag
        $selected = Select-File $context.Form $context.Controls.LogFile.Text $context.LogSettings.Dialog
        if ($selected) { $context.Controls.LogFile.Text = $selected }
    })
    $controls.Compress.Add_CheckedChanged({
        param($sender, $eventArgs)
        $sender.Tag.Controls.ArchiveName.Enabled = $sender.Checked -and !$sender.Tag.Busy
    })
    $controls.Scan.Add_Click({
        param($sender, $eventArgs)
        Invoke-Job $sender.Tag $false
    })
    $controls.Run.Add_Click({
        param($sender, $eventArgs)
        Invoke-Job $sender.Tag $true
    })
    $controls.Save.Add_Click({
        param($sender, $eventArgs)
        $context = $sender.Tag
        try {
            Export-Configuration $context.SettingsFile (Get-Settings $context.Controls)
            $context.Controls.Status.Text = $context.Messages.Saved
        } catch {
            Show-Error $context.Form $_.Exception.Message $context.Messages.ErrorTitle
        }
    })
    $controls.Close.Add_Click({
        param($sender, $eventArgs)
        $sender.Tag.Form.Close()
    })
    $Context.Form.Add_FormClosing({
        param($sender, $eventArgs)
        if ($sender.Tag.Busy) { $eventArgs.Cancel = $true }
    })
}

# Main
function Main {
    $ErrorActionPreference = 'Stop'
    Initialize-Application $MODULE_DIRECTORY $MODULES $ASSEMBLIES
    $layout = Import-JsonFile $FORM_FILE
    $settings = Import-Configuration $SETTINGS_FILE
    $form = New-ApplicationForm $layout.form
    try {
        $controls = Initialize-Controls $form $layout.controls
        Set-Settings $controls $settings
        $context = @{
            Form = $form
            Controls = $controls
            SettingsFile = $SETTINGS_FILE
            ReviewFormFile = $REVIEW_FORM_FILE
            JobControls = @($JOB_CONTROLS | ForEach-Object { $controls[$_] })
            Messages = $MESSAGES
            LogSettings = $LOG_SETTINGS
            Progress = New-ProgressCallback $controls.Progress $controls.Status
            Busy = $false
        }
        Initialize-Events $context
        [void]$form.ShowDialog()
    } finally {
        $form.Dispose()
    }
}

Main
