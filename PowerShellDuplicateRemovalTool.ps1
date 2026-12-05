#requires -Version 5.1

# ==================================================
# APPLICATION CONSTANTS
# ==================================================

$MODULE_DIRECTORY = Join-Path $PSScriptRoot 'modules'
$CONFIG_DIRECTORY = Join-Path $PSScriptRoot 'config'
$SETTINGS_FILE = Join-Path $CONFIG_DIRECTORY 'PowerShellDuplicateRemovalTool.json'
$FORM_FILE = Join-Path $CONFIG_DIRECTORY 'FormLayout.json'
$REVIEW_FORM_FILE = Join-Path $CONFIG_DIRECTORY 'ReviewFormLayout.json'

$MODULES = @(
    'FileUtils'
    'DuplicateUtils'
    'ArchiveUtils'
    'ConfigUtils'
    'FormUtils'
    'LoggingUtils'
    'ReviewUtils'
    'RestoreUtils'
)

$ASSEMBLIES = @(
    'System.Windows.Forms'
    'System.Drawing'
    'System.IO.Compression'
    'System.IO.Compression.FileSystem'
)

$JOB_CONTROLS = @(
    'SourceDirectory'
    'DestinationDirectory'
    'BrowseSource'
    'BrowseDestination'
    'LogFile'
    'BrowseLog'
    'KeepOldest'
    'KeepNewest'
    'Compress'
    'ArchiveName'
    'Scan'
    'Run'
    'Restore'
    'Save'
    'Close'
)

$CATEGORIES = @(
    'SameDirectoryCopy'
    'SameDirectoryOther'
    'CrossDirectorySameName'
    'CrossDirectoryOther'
)

$DEFAULT_SELECTION = @(
    'SameDirectoryCopy'
)

$SAME_DIRECTORY_SELECTION = @(
    'SameDirectoryCopy'
    'SameDirectoryOther'
)

$LOG_SETTINGS = @{
    Extension = '.log'
    TimestampFormat = 'yyyy-MM-dd HH:mm:ss.fff zzz'
    Dialog = [PSCustomObject]@{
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
    Reviewing = 'Review duplicate candidates...'
    Moving = 'Moving selected duplicate files...'
    Compressing = 'Compressing and verifying...'
    Cleaning = 'Cleaning affected empty directories...'
    RestoreChoice = "Restore from a manifest or ZIP archive?`n`nYes: select a manifest or ZIP archive.`nNo: select a legacy uncompressed backup folder.`nCancel: exit."
    RestoreFilter = 'Restore manifests (RestoreManifest_*.json)|RestoreManifest_*.json|ZIP archives (*.zip)|*.zip'
    RestorePreparing = 'Preparing restore preview...'
    Restoring = 'Restoring verified files...'
    RestoreCancelled = 'Restore cancelled; no files copied.'
    RestoreConfirmation = "Restore {0} files to:`n{1}`n`nIdentical: {2}`nConflicts: {3}`nMissing: {4}`n`nBackups will be retained. Existing files will not be overwritten. See the log for the full preview."
    RestoreLegacy = "This backup has no manifest. Restore paths will be inferred from the stored directory structure. Collision-renamed filenames cannot be recovered automatically. Continue?"
    RestoreDone = 'Restore completed: {0} restored, {1} identical, {2} conflicts, {3} missing, {4} errors.'
    Cancelled = 'Cancelled; no files moved.'
    Completed = 'Completed successfully'
    Failed = 'Stopped with error; review log and destination.'
    Saved = 'Settings saved'
    ErrorTitle = 'Error'
    ReviewErrorTitle = 'Review error'
}


# ==================================================
# MAIN
# ==================================================

function Main {
    $ErrorActionPreference = 'Stop'
    $form = $null
    try {
        # APPLICATION INITIALISATION
        foreach ($assembly in $ASSEMBLIES) {
            Add-Type -AssemblyName $assembly
        }
        [Windows.Forms.Application]::EnableVisualStyles()
        foreach ($module in $MODULES) {
            Import-Module `
                -Name (Join-Path $MODULE_DIRECTORY "$module.psm1") `
                -DisableNameChecking `
                -ErrorAction Stop
        }
        # CONFIGURATION
        $configuration = Import-JsonFile -Path $SETTINGS_FILE
        $settings = $configuration.duplicate_keys
        $layout = Import-JsonFile -Path $FORM_FILE
        $reviewLayout = Import-JsonFile -Path $REVIEW_FORM_FILE
        if ($null -eq $settings) {
            throw 'Missing duplicate_keys configuration.'
        }
        # MAIN WINDOW
        $form = New-ApplicationForm -Settings $layout.form
        Set-ControlProperties `
            -Control $form `
            -Properties $layout.form.properties
        $controls = Initialize-Controls `
            -Form $form `
            -Definitions $layout.controls
        foreach ($definition in $layout.controls) {
            $control = $controls[$definition.name]
            Set-ControlProperties `
                -Control $control `
                -Properties $definition.properties
            $bounds = Get-ControlBounds `
                -ClientSize $form.ClientSize `
                -Definition $definition
            Set-ControlBounds `
                -Control $control `
                -Bounds $bounds
        }
        $form.MinimumSize = $form.Size
        # INITIAL SETTINGS
        $controls.SourceDirectory.Text = [string]$settings.source_directory
        $controls.DestinationDirectory.Text = [string]$settings.removed_files_directory
        $controls.KeepOldest.Checked = [bool]$settings.remove_latest_creation_date
        $controls.KeepNewest.Checked = -not $controls.KeepOldest.Checked
        $controls.Compress.Checked = [bool]$settings.compress_removed_files
        $controls.ArchiveName.Text = [string]$settings.archive_name
        $controls.LogFile.Text = [string]$settings.log_file
        $controls.ArchiveName.Enabled = $controls.Compress.Checked
        # APPLICATION CONTEXT
        $context = @{
            Form = $form
            Controls = $controls
            Layout = $layout
            ReviewLayout = $reviewLayout
            SettingsFile = $SETTINGS_FILE
            LogSettings = $LOG_SETTINGS
            Messages = $MESSAGES
            Categories = $CATEGORIES
            DefaultSelection = $DEFAULT_SELECTION
            SameDirectorySelection = $SAME_DIRECTORY_SELECTION
            JobControls = @(
                $JOB_CONTROLS | ForEach-Object { $controls[$_] }
            )
            Busy = $false
        }
        $form.Tag = $context
        # WINDOW RESIZING
        $resizeEvent = {
            param($sender, $eventArgs)
            $ctx = $sender.Tag
            if ($null -eq $ctx -or
                $sender.IsDisposed -or
                $sender.WindowState -eq 'Minimized') {
                return
            }
            $sender.SuspendLayout()
            try {
                foreach ($definition in $ctx.Layout.controls) {
                    $bounds = Get-ControlBounds `
                        -ClientSize $sender.ClientSize `
                        -Definition $definition
                    Set-ControlBounds `
                        -Control $ctx.Controls[$definition.name] `
                        -Bounds $bounds
                }
                if ($ctx.Layout.columns) {
                    $list = $ctx.Controls.Details
                    if ($list.Columns.Count -eq $ctx.Layout.columns.Count) {
                        $availableWidth = [Math]::Max(
                            0,
                            $list.ClientSize.Width -
                            [Windows.Forms.SystemInformation]::VerticalScrollBarWidth
                        )
                        $widths = @(Get-ReviewColumnWidths `
                            -AvailableWidth $availableWidth `
                            -Percentages @(
                                $ctx.Layout.columns |
                                    ForEach-Object { $_.width_percent }
                            ))
                        for ($index = 0; $index -lt $widths.Count; $index++) {
                            $list.Columns[$index].Width = $widths[$index]
                        }
                    }
                }
            }
            finally {
                $sender.ResumeLayout($true)
            }
        }
        $context.ResizeEvent = $resizeEvent
        $form.Add_Resize($resizeEvent)
        # DIRECTORY SELECTION EVENTS
        $controls.BrowseSource.Add_Click({
            param($sender, $eventArgs)
            $ctx = $sender.FindForm().Tag
            $selected = Select-Directory `
                -Owner $ctx.Form `
                -Initial $ctx.Controls.SourceDirectory.Text
            if ($selected) {
                $ctx.Controls.SourceDirectory.Text = $selected
            }
        })
        $controls.BrowseDestination.Add_Click({
            param($sender, $eventArgs)
            $ctx = $sender.FindForm().Tag
            $selected = Select-Directory `
                -Owner $ctx.Form `
                -Initial $ctx.Controls.DestinationDirectory.Text
            if ($selected) {
                $ctx.Controls.DestinationDirectory.Text = $selected
            }
        })
        # LOG FILE SELECTION EVENT
        $controls.BrowseLog.Add_Click({
            param($sender, $eventArgs)
            $ctx = $sender.FindForm().Tag
            $selected = Select-File `
                -Owner $ctx.Form `
                -Initial $ctx.Controls.LogFile.Text `
                -Settings $ctx.LogSettings.Dialog
            if ($selected) {
                $ctx.Controls.LogFile.Text = $selected
            }
        })
        # COMPRESSION OPTION EVENT
        $controls.Compress.Add_CheckedChanged({
            param($sender, $eventArgs)
            $ctx = $sender.FindForm().Tag
            $ctx.Controls.ArchiveName.Enabled = (
                $sender.Checked -and -not $ctx.Busy
            )
        })
        # SAVE SETTINGS EVENT
        $controls.Save.Add_Click({
            param($sender, $eventArgs)
            $ErrorActionPreference = 'Stop'
            $ctx = $sender.FindForm().Tag
            $controls = $ctx.Controls
            try {
                $configuration = @{
                    duplicate_keys = @{
                        source_directory = $controls.SourceDirectory.Text
                        removed_files_directory = $controls.DestinationDirectory.Text
                        remove_latest_creation_date = $controls.KeepOldest.Checked
                        compress_removed_files = $controls.Compress.Checked
                        archive_name = $controls.ArchiveName.Text
                        log_file = $controls.LogFile.Text
                    }
                }
                Export-JsonFile `
                    -Path $ctx.SettingsFile `
                    -Data $configuration
                $controls.Status.Text = $ctx.Messages.Saved
            }
            catch {
                Show-Error `
                    -Owner $ctx.Form `
                    -Message $_.Exception.Message `
                    -Title $ctx.Messages.ErrorTitle
            }
        })
        # REVIEW SELECTION EVENT
        $reviewSelectionEvent = {
            param($sender, $eventArgs)
            $ErrorActionPreference = 'Stop'
            $owner = $sender.FindForm()
            if ($null -eq $owner -or $owner.IsDisposed) {
                return
            }
            $review = $owner.Tag
            if ($null -eq $review -or
                -not $review.Initialised -or
                $review.Updating -or
                $review.Failed) {
                return
            }
            $review.Updating = $true
            try {
                switch ($sender.Name) {
                    'Obvious' {
                        $review.Selection = @(Get-ReviewSelection `
                            -Duplicates $review.Duplicates `
                            -Categories $review.DefaultSelection)
                    }
                    'SameDirectory' {
                        $review.Selection = @(Get-ReviewSelection `
                            -Duplicates $review.Duplicates `
                            -Categories $review.SameDirectorySelection)
                    }
                    'Clear' {
                        $review.Selection = @()
                    }
                    'Details' {
                        if ($null -eq $eventArgs.Item) {
                            throw 'Review event does not contain a list item.'
                        }
                        if ($null -eq $eventArgs.Item.Tag) {
                            throw 'Review item does not contain a duplicate record.'
                        }
                        $path = [string]$eventArgs.Item.Tag.Path
                        if ([string]::IsNullOrWhiteSpace($path)) {
                            throw 'Review item contains an invalid file path.'
                        }
                        if (-not $review.ByPath.ContainsKey($path)) {
                            throw "Unknown review item: $path"
                        }
                        $selectedPaths = @{}
                        foreach ($selectedPath in $review.Selection) {
                            if ([string]::IsNullOrWhiteSpace($selectedPath)) {
                                throw 'Review selection contains an invalid file path.'
                            }
                            if (-not $review.ByPath.ContainsKey($selectedPath)) {
                                throw "Unknown selected file: $selectedPath"
                            }
                            $selectedPaths[$selectedPath] = $true
                        }
                        if ($eventArgs.Item.Checked) {
                            $selectedPaths[$path] = $true
                        }
                        else {
                            $selectedPaths.Remove($path)
                        }
                        $review.Selection = @($selectedPaths.Keys)
                    }
                    default {
                        if ($review.Categories -contains $sender.Name) {
                            $members = @($review.Groups[$sender.Name])
                            $review.Selection = @(Get-CategorySelection `
                                -Members $members `
                                -SelectedPaths $review.Selection)
                        }
                    }
                }
                # VALIDATE CURRENT SELECTION
                foreach ($path in $review.Selection) {
                    if ([string]::IsNullOrWhiteSpace($path)) {
                        throw 'Review selection contains an invalid file path.'
                    }
                    if (-not $review.ByPath.ContainsKey($path)) {
                        throw "Unknown selected duplicate: $path"
                    }
                }
                # UPDATE REVIEW ITEMS
                foreach ($item in $review.Controls.Details.Items) {
                    if ($null -eq $item.Tag -or
                        [string]::IsNullOrWhiteSpace([string]$item.Tag.Path)) {
                        throw 'Review list contains an invalid duplicate record.'
                    }
                }
                Set-ReviewItemSelection `
                    -List $review.Controls.Details `
                    -SelectedPaths $review.Selection
                # UPDATE REVIEW STATISTICS
                $selected = @(Get-SelectedDuplicates `
                    -Duplicates $review.Duplicates `
                    -SelectedPaths $review.Selection)
                $statistics = Get-ReviewStatistics `
                    -Duplicates $review.Duplicates `
                    -Selected $selected
                $formattedSize = Format-ReviewSize `
                    -Bytes $statistics.SelectedBytes
                $review.Controls.Selected.Text = 'Selected: {0:N0}' -f $statistics.SelectedCount
                $review.Controls.Data.Text = "Selected data: $formattedSize"
                $review.Controls.Summary.Text = 'Move {0:N0} files and leave the remaining {1:N0} candidates untouched.' -f $statistics.SelectedCount, $statistics.RemainingCount
                $review.Controls.Proceed.Enabled = (
                    $review.AllowMove -and
                    $statistics.SelectedCount -gt 0
                )
                # UPDATE CATEGORY STATISTICS
                foreach ($category in $review.Categories) {
                    $members = @($review.Groups[$category])
                    $statistics = Get-CategoryStatistics `
                        -Members $members `
                        -SelectedPaths $review.Selection
                    $review.Controls[$category].CheckState = $statistics.CheckState
                    $review.Controls[($category + 'Action')].Text = if ($statistics.SelectedCount -eq 0) {
                        'Keep'
                    }
                    elseif ($statistics.SelectedCount -eq $statistics.TotalCount) {
                        'Move'
                    }
                    else {
                        "Move $($statistics.SelectedCount)"
                    }
                }
            }
            catch {
                $review.Failed = $true
                $review.Controls.Proceed.Enabled = $false
                $errorMessage = @(
                    $_.Exception.Message
                    $_.InvocationInfo.PositionMessage
                    $_.ScriptStackTrace
                ) -join "`r`n"
                Show-Error `
                    -Owner $owner `
                    -Message $errorMessage `
                    -Title $review.Messages.ReviewErrorTitle
            }
            finally {
                $review.Updating = $false
            }
        }
        $context.ReviewSelectionEvent = $reviewSelectionEvent
        # SCAN, RUN AND RESTORE EVENTS
        $jobEvent = {
            param($sender, $eventArgs)
            $ErrorActionPreference = 'Stop'
            $ctx = $sender.FindForm().Tag
            if ($ctx.Busy) {
                return
            }
            $ctx.Busy = $true
            $move = $sender.Name -eq 'Run'
            $restore = $sender.Name -eq 'Restore'
            $controls = $ctx.Controls
            $writer = $null
            $archiveLock = $null
            $reviewForm = $null
            $archivePath = $null
            try {
                Set-ControlsEnabled `
                    -Controls $ctx.JobControls `
                    -Enabled $false
                $controls.Log.Clear()
                $controls.Progress.Value = $controls.Progress.Minimum
                # READ CURRENT SETTINGS
                $settings = @{
                    source_directory = $controls.SourceDirectory.Text
                    removed_files_directory = $controls.DestinationDirectory.Text
                    remove_latest_creation_date = $controls.KeepOldest.Checked
                    compress_removed_files = $controls.Compress.Checked
                    archive_name = $controls.ArchiveName.Text
                    log_file = $controls.LogFile.Text
                }
                # RESOLVE DIRECTORY PATHS
                $source = Resolve-DirectoryPath `
                    -Path $settings.source_directory
                $destination = Resolve-DirectoryPath `
                    -Path $settings.removed_files_directory
                # VALIDATE DIRECTORY PATHS
                $paths = Test-DirectoryPaths `
                    -Source $source `
                    -Destination $destination
                Assert-SafePath -Path $paths.Source
                Assert-SafePath -Path $paths.Destination
                # VALIDATE LOG FILE
                $logPath = Test-LogFilePath `
                    -Path $settings.log_file `
                    -ExcludedDirectories @(
                        $paths.Source
                        $paths.Destination
                    ) `
                    -Extension $ctx.LogSettings.Extension
                Assert-SafePath -Path $logPath
                $writer = Open-LogFile -Path $logPath
                # INITIAL LOG MESSAGES
                $mode = if ($restore) {
                    'Restore'
                }
                elseif ($move) {
                    'Run'
                }
                else {
                    'Find duplicates'
                }
                $messages = @(
                    "--- START: $mode ---"
                    "Source: $($paths.Source)"
                    "Destination: $($paths.Destination)"
                    "Keep oldest: $($settings.remove_latest_creation_date)"
                    "Compression: $($settings.compress_removed_files)"
                    "Archive: $($settings.archive_name)"
                )
                foreach ($message in $messages) {
                    $line = Format-LogMessage `
                        -Message $message `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    Write-LogMessage -Writer $writer -Message $line
                    $controls.Log.AppendText("$line`r`n")
                }
                # RESTORE BACKUP SELECTION AND PREVIEW
                if ($restore) {
                    Assert-RestorePath -Path $paths.Source
                    Assert-RestorePath -Path $paths.Destination
                    if (-not [IO.Directory]::Exists($paths.Destination)) {
                        throw 'Backup directory does not exist.'
                    }
                    $controls.Status.Text = $ctx.Messages.RestorePreparing
                    $controls.Status.Refresh()
                    $choice = [Windows.Forms.MessageBox]::Show(
                        $ctx.Form,
                        $ctx.Messages.RestoreChoice,
                        'Restore',
                        [Windows.Forms.MessageBoxButtons]::YesNoCancel,
                        [Windows.Forms.MessageBoxIcon]::Question
                    )
                    $backup = $null
                    if ($choice -eq 'Yes') {
                        $dialog = New-Object Windows.Forms.OpenFileDialog
                        try {
                            $dialog.Title = 'Select restore manifest or ZIP archive'
                            $dialog.InitialDirectory = $paths.Destination
                            $dialog.Filter = $ctx.Messages.RestoreFilter
                            $dialog.CheckFileExists = $true
                            $dialog.Multiselect = $false
                            if ($dialog.ShowDialog($ctx.Form) -eq 'OK') {
                                $backup = $dialog.FileName
                            }
                        }
                        finally {
                            $dialog.Dispose()
                        }
                    }
                    elseif ($choice -eq 'No') {
                        $backup = Select-Directory `
                            -Owner $ctx.Form `
                            -Initial $paths.Destination
                    }
                    if (-not $backup) {
                        $controls.Status.Text = $ctx.Messages.RestoreCancelled
                        return
                    }
                    $backup = [IO.Path]::GetFullPath($backup).TrimEnd('\','/')
                    if ($backup -ne $paths.Destination -and
                        -not $backup.StartsWith(
                            $paths.Destination + '\',
                            [StringComparison]::OrdinalIgnoreCase
                        )) {
                        throw 'Select a backup within the removed files directory.'
                    }
                    Assert-RestorePath -Path $backup
                    $manifestFiles = @(Get-RestoreManifests `
                        -Directory $paths.Destination)
                    $restoreEntries = @()
                    $legacy = $false
                    # RESTORE FROM MANIFEST
                    if ([IO.File]::Exists($backup) -and
                        [IO.Path]::GetExtension($backup) -eq '.json') {
                        $manifest = Read-RestoreManifest -Path $backup
                        [void](Test-RestoreManifest `
                            -Manifest $manifest `
                            -Source $paths.Source `
                            -Destination $paths.Destination)
                        $restoreEntries = @($manifest.Entries)
                    }
                    # RESTORE FROM ZIP
                    elseif ([IO.File]::Exists($backup) -and
                        [IO.Path]::GetExtension($backup) -eq '.zip') {
                        $matchingManifests = @(
                            foreach ($manifestFile in $manifestFiles) {
                                Assert-RestorePath -Path $manifestFile.FullName
                                $candidateManifest = Read-RestoreManifest `
                                    -Path $manifestFile.FullName
                                if (@($candidateManifest.Entries |
                                    Where-Object {
                                        $_.StorageType -eq 'Archive' -and
                                        $_.StoredPath -eq $backup
                                    }).Count -gt 0) {
                                    $candidateManifest
                                }
                            }
                        )
                        if ($matchingManifests.Count -gt 1) {
                            throw 'Multiple manifests reference this archive. Select the required manifest directly.'
                        }
                        if ($matchingManifests.Count -eq 1) {
                            $manifest = $matchingManifests[0]
                            [void](Test-RestoreManifest `
                                -Manifest $manifest `
                                -Source $paths.Source `
                                -Destination $paths.Destination)
                            $restoreEntries = @(
                                $manifest.Entries |
                                    Where-Object {
                                        $_.StorageType -eq 'Archive' -and
                                        $_.StoredPath -eq $backup
                                    }
                            )
                        }
                        else {
                            $legacy = $true
                            $restoreEntries = @(
                                foreach ($entry in (Get-ArchiveFileEntries -Path $backup)) {
                                    $target = Get-RestoreTargetPath `
                                        -Root $paths.Source `
                                        -RelativePath $entry.RelativePath
                                    New-RestoreManifestEntry `
                                        -OriginalPath $target `
                                        -StoredPath $backup `
                                        -Hash $entry.Hash `
                                        -Size $entry.Size `
                                        -StorageType Archive `
                                        -ArchiveEntry $entry.EntryName
                                }
                            )
                        }
                    }
                    # RESTORE FROM UNCOMPRESSED DIRECTORY
                    elseif ([IO.Directory]::Exists($backup)) {
                        if ($manifestFiles.Count -gt 0) {
                            throw 'Restore manifests exist. Select the required manifest instead of restoring an entire backup folder.'
                        }
                        $legacy = $true
                        $discovery = Get-Files -Directory $backup
                        $restoreEntries = @(
                            foreach ($file in $discovery.Files) {
                                if ($file.DirectoryName -eq $paths.Destination -and
                                    $file.Extension -eq '.zip') {
                                    $controls.Log.AppendText(
                                        "[SKIP] Root ZIP; restore separately: $($file.FullName)`r`n"
                                    )
                                    continue
                                }
                                if ($file.Name -like 'RestoreManifest_*.json') {
                                    throw 'Manifest found in the backup folder. Select it directly.'
                                }
                                Assert-RestorePath -Path $file.FullName
                                $relative = Get-RestoreRelativePath `
                                    -Root $paths.Destination `
                                    -Path $file.FullName
                                $target = Get-RestoreTargetPath `
                                    -Root $paths.Source `
                                    -RelativePath $relative
                                $hash = Get-FileSHA256 -Path $file.FullName
                                New-RestoreManifestEntry `
                                    -OriginalPath $target `
                                    -StoredPath $file.FullName `
                                    -Hash $hash `
                                    -Size $file.Length `
                                    -StorageType File
                            }
                        )
                    }
                    else {
                        throw 'Select a valid restore manifest, ZIP archive or backup folder.'
                    }
                    # CONFIRM LEGACY RESTORE
                    if ($legacy) {
                        $confirmed = Show-Confirmation `
                            -Owner $ctx.Form `
                            -Message $ctx.Messages.RestoreLegacy `
                            -Title 'Legacy restore'
                        if (-not $confirmed) {
                            $controls.Status.Text = $ctx.Messages.RestoreCancelled
                            return
                        }
                    }
                    # VALIDATE RESTORE PLAN AND BACKUP CONTENTS
                    $restorePlan = New-Object 'System.Collections.Generic.List[object]'
                    $archiveCache = @{}
                    $restoreTargets = @{}
                    foreach ($entry in $restoreEntries) {
                        $relative = Get-RestoreRelativePath `
                            -Root $paths.Source `
                            -Path $entry.OriginalPath
                        $target = Get-RestoreTargetPath `
                            -Root $paths.Source `
                            -RelativePath $relative
                        $storedRelative = Get-RestoreRelativePath `
                            -Root $paths.Destination `
                            -Path $entry.StoredPath
                        $stored = Get-RestoreTargetPath `
                            -Root $paths.Destination `
                            -RelativePath $storedRelative
                        if ($restoreTargets.ContainsKey($target)) {
                            throw "Repeated restore target: $target"
                        }
                        $restoreTargets[$target] = $true
                        Assert-RestorePath -Path $target
                        Assert-RestorePath -Path $stored
                        $status = Get-RestoreFileStatus `
                            -Path $target `
                            -Hash $entry.Hash
                        if ($status -eq 'Ready') {
                            if (-not [IO.File]::Exists($stored)) {
                                $status = 'Missing'
                            }
                            elseif ($entry.StorageType -eq 'Archive') {
                                if (-not $archiveCache.ContainsKey($stored)) {
                                    $archiveCache[$stored] = @(
                                        Get-ArchiveFileEntries -Path $stored
                                    )
                                }
                                $matches = @(
                                    $archiveCache[$stored] |
                                        Where-Object {
                                            $_.EntryName -ceq $entry.ArchiveEntry
                                        }
                                )
                                if ($matches.Count -ne 1) {
                                    $status = 'Missing'
                                }
                                elseif ($matches[0].Hash -ne $entry.Hash -or
                                    $matches[0].Size -ne $entry.Size) {
                                    throw "Backup archive contents changed: $($entry.ArchiveEntry)"
                                }
                            }
                            else {
                                $hash = Get-FileSHA256 -Path $stored
                                if ($hash -ne $entry.Hash) {
                                    throw "Backup file contents changed: $stored"
                                }
                            }
                        }
                        $restorePlan.Add([PSCustomObject]@{
                            OriginalPath = $target
                            StoredPath = $stored
                            StorageType = $entry.StorageType
                            ArchiveEntry = $entry.ArchiveEntry
                            Hash = $entry.Hash
                            Size = $entry.Size
                            Status = $status
                        })
                        $line = Format-LogMessage `
                            -Message "[PREVIEW $status] $target" `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                    }
                    # RESTORE SUMMARY
                    $statistics = Get-RestoreStatistics `
                        -Entries $restorePlan.ToArray()
                    if ($statistics.ReadyCount -eq 0) {
                        $controls.Status.Text = 'No files ready to restore.'
                        return
                    }
                    $confirmation = $ctx.Messages.RestoreConfirmation -f `
                        $statistics.ReadyCount,
                        $paths.Source,
                        $statistics.IdenticalCount,
                        $statistics.ConflictCount,
                        $statistics.MissingCount
                    $confirmed = Show-Confirmation `
                        -Owner $ctx.Form `
                        -Message $confirmation `
                        -Title 'Confirm restore'
                    if (-not $confirmed) {
                        $controls.Status.Text = $ctx.Messages.RestoreCancelled
                        return
                    }
                    # RESTORE VERIFIED FILES WITHOUT OVERWRITING
                    $controls.Status.Text = $ctx.Messages.Restoring
                    $controls.Status.Refresh()
                    $restoredCount = 0
                    $identicalCount = $statistics.IdenticalCount
                    $conflictCount = $statistics.ConflictCount
                    $missingCount = $statistics.MissingCount
                    $errorCount = 0
                    $done = 0
                    foreach ($entry in $restorePlan) {
                        if ($entry.Status -ne 'Ready') {
                            continue
                        }
                        try {
                            Assert-RestorePath -Path $entry.OriginalPath
                            Assert-RestorePath -Path $entry.StoredPath
                            $status = Get-RestoreFileStatus `
                                -Path $entry.OriginalPath `
                                -Hash $entry.Hash
                            if ($status -eq 'Identical') {
                                $identicalCount++
                            }
                            elseif ($status -eq 'Conflict') {
                                $conflictCount++
                            }
                            elseif (-not [IO.File]::Exists($entry.StoredPath)) {
                                $status = 'Missing'
                                $missingCount++
                            }
                            else {
                                $parent = [IO.Path]::GetDirectoryName(
                                    $entry.OriginalPath
                                )
                                [void](Initialize-RestoreDirectory `
                                    -Path $parent)
                                Assert-RestorePath -Path $entry.OriginalPath
                                if ($entry.StorageType -eq 'Archive') {
                                    [void](Export-ArchiveFile `
                                        -ArchivePath $entry.StoredPath `
                                        -EntryName $entry.ArchiveEntry `
                                        -Destination $entry.OriginalPath `
                                        -Hash $entry.Hash)
                                }
                                else {
                                    [void](Copy-RestoreFile `
                                        -Source $entry.StoredPath `
                                        -Destination $entry.OriginalPath `
                                        -Hash $entry.Hash)
                                }
                                $status = 'Restored'
                                $restoredCount++
                            }
                            $message = "[$status] $($entry.OriginalPath)"
                        }
                        catch {
                            $errorCount++
                            $message = "[ERROR] $($entry.OriginalPath): $($_.Exception.Message)"
                        }
                        $line = Format-LogMessage `
                            -Message $message `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                        $done++
                        $value = Get-ProgressValue `
                            -Done $done `
                            -Total $statistics.ReadyCount `
                            -Maximum $controls.Progress.Maximum
                        Set-ProgressDisplay `
                            -ProgressBar $controls.Progress `
                            -Value $value
                    }
                    # RESTORE COMPLETION
                    $message = $ctx.Messages.RestoreDone -f `
                        $restoredCount,
                        $identicalCount,
                        $conflictCount,
                        $missingCount,
                        $errorCount
                    $controls.Status.Text = $message
                    $line = Format-LogMessage `
                        -Message $message `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    Write-LogMessage -Writer $writer -Message $line
                    $controls.Log.AppendText("$line`r`n")
                    return
                }
                # VALIDATE ARCHIVE NAME
                if ($move -and $settings.compress_removed_files) {
                    $archivePath = Get-ArchivePath `
                        -Destination $paths.Destination `
                        -Name $settings.archive_name
                }
                # SAVE CURRENT SETTINGS
                Export-JsonFile `
                    -Path $ctx.SettingsFile `
                    -Data @{ duplicate_keys = $settings }
                # FILE DISCOVERY
                $controls.Status.Text = $ctx.Messages.Scanning
                $controls.Status.Refresh()
                $discovery = Get-Files -Directory $paths.Source
                $files = @($discovery.Files)
                foreach ($skipped in $discovery.Skipped) {
                    $line = Format-LogMessage `
                        -Message "[SKIP] $skipped" `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    Write-LogMessage -Writer $writer -Message $line
                    $controls.Log.AppendText("$line`r`n")
                }
                $line = Format-LogMessage `
                    -Message "Files found: $($files.Count)" `
                    -TimestampFormat $ctx.LogSettings.TimestampFormat
                Write-LogMessage -Writer $writer -Message $line
                $controls.Log.AppendText("$line`r`n")
                # GROUP FILES BY SIZE
                $sizeGroups = @(Get-DuplicateSizeGroups -Files $files)
                $duplicateCandidates = New-Object 'System.Collections.Generic.List[object]'
                $pendingCount = [long]($sizeGroups | Measure-Object -Property Count -Sum).Sum
                $done = $files.Count - $pendingCount
                # HASH MATCHING
                foreach ($sizeGroup in $sizeGroups) {
                    $hashedFiles = New-Object 'System.Collections.Generic.List[object]'
                    foreach ($file in $sizeGroup.Group) {
                        $hash = Get-FileSHA256 -Path $file.FullName
                        $hashedFiles.Add([PSCustomObject]@{
                            File = $file
                            Hash = $hash
                        })
                        $done++
                        $value = Get-ProgressValue `
                            -Done $done `
                            -Total $files.Count `
                            -Maximum $controls.Progress.Maximum
                        Set-ProgressDisplay `
                            -ProgressBar $controls.Progress `
                            -Value $value
                        $controls.Status.Text = "$done / $($files.Count) files"
                        $controls.Status.Refresh()
                    }
                    $hashGroups = @(Get-DuplicateHashGroups `
                        -Files $hashedFiles.ToArray())
                    # VERIFY MATCHING CONTENTS
                    foreach ($hashGroup in $hashGroups) {
                        $verifiedGroups = New-Object 'System.Collections.Generic.List[object]'
                        foreach ($record in $hashGroup.Group) {
                            $file = $record.File
                            $matched = $null
                            foreach ($verifiedGroup in $verifiedGroups) {
                                $identical = Test-FileContents `
                                    -First $verifiedGroup[0].FullName `
                                    -Second $file.FullName
                                if ($identical) {
                                    $matched = $verifiedGroup
                                    break
                                }
                            }
                            if ($null -eq $matched) {
                                $matched = New-Object 'System.Collections.Generic.List[System.IO.FileInfo]'
                                $verifiedGroups.Add($matched)
                            }
                            $matched.Add($file)
                        }
                        # CLASSIFY VERIFIED DUPLICATES
                        foreach ($verifiedGroup in $verifiedGroups) {
                            if ($verifiedGroup.Count -lt 2) {
                                continue
                            }
                            $originalNames = @{}
                            foreach ($file in $verifiedGroup) {
                                $originalName = Get-CopyOriginalName `
                                    -Name $file.Name
                                $originalNames[$file.FullName] = $originalName
                            }
                            $candidates = @(New-DuplicateCandidates `
                                -Files $verifiedGroup.ToArray() `
                                -Hash $hashGroup.Name `
                                -KeepOldest $settings.remove_latest_creation_date `
                                -OriginalNames $originalNames)
                            foreach ($duplicate in $candidates) {
                                $duplicateCandidates.Add($duplicate)
                                $messages = @(
                                    "Duplicate [$($duplicate.Category)]: $($duplicate.Path)"
                                    "  Retain: $($duplicate.Retained)"
                                )
                                foreach ($message in $messages) {
                                    $line = Format-LogMessage `
                                        -Message $message `
                                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                                    Write-LogMessage `
                                        -Writer $writer `
                                        -Message $line
                                    $controls.Log.AppendText("$line`r`n")
                                }
                            }
                        }
                    }
                }
                $duplicates = @($duplicateCandidates.ToArray())
                $line = Format-LogMessage `
                    -Message "[OK] Total duplicate files found: $($duplicates.Count)" `
                    -TimestampFormat $ctx.LogSettings.TimestampFormat
                Write-LogMessage -Writer $writer -Message $line
                $controls.Log.AppendText("$line`r`n")
                $controls.Progress.Value = $controls.Progress.Maximum
                # VALIDATE DUPLICATE RECORDS
                $duplicatesByPath = @{}
                foreach ($duplicate in $duplicates) {
                    if ($null -eq $duplicate) {
                        throw 'Duplicate scan returned a null record.'
                    }
                    if ([string]::IsNullOrWhiteSpace([string]$duplicate.Path)) {
                        throw 'Duplicate record contains an invalid file path.'
                    }
                    if ([string]::IsNullOrWhiteSpace([string]$duplicate.Retained)) {
                        throw "Missing retained file: $($duplicate.Path)"
                    }
                    if ([string]::IsNullOrWhiteSpace([string]$duplicate.Category)) {
                        throw "Missing duplicate category: $($duplicate.Path)"
                    }
                    if ($duplicate.Category -notin $ctx.Categories) {
                        throw "Unknown duplicate category: $($duplicate.Category)"
                    }
                    if ($duplicate.Hash -notmatch '^[A-Fa-f0-9]{64}$') {
                        throw "Invalid duplicate hash: $($duplicate.Path)"
                    }
                    if ($null -eq $duplicate.Size -or
                        $duplicate.Size -lt 0) {
                        throw "Invalid duplicate size: $($duplicate.Path)"
                    }
                    if ($duplicate.Path -eq $duplicate.Retained) {
                        throw "Duplicate points to itself: $($duplicate.Path)"
                    }
                    if ($duplicatesByPath.ContainsKey($duplicate.Path)) {
                        throw "Repeated duplicate record: $($duplicate.Path)"
                    }
                    $duplicatesByPath[$duplicate.Path] = $duplicate
                }
                # DUPLICATE REVIEW
                $selected = @()
                if ($duplicates.Count -gt 0) {
                    $controls.Status.Text = $ctx.Messages.Reviewing
                    $controls.Status.Refresh()
                    $layout = $ctx.ReviewLayout
                    $reviewForm = New-ApplicationForm `
                        -Settings $layout.form
                    $reviewForm.SuspendLayout()
                    Set-ControlProperties `
                        -Control $reviewForm `
                        -Properties $layout.form.properties
                    $reviewControls = Initialize-Controls `
                        -Form $reviewForm `
                        -Definitions $layout.controls
                    foreach ($definition in $layout.controls) {
                        $control = $reviewControls[$definition.name]
                        Set-ControlProperties `
                            -Control $control `
                            -Properties $definition.properties
                        $bounds = Get-ControlBounds `
                            -ClientSize $reviewForm.ClientSize `
                            -Definition $definition
                        Set-ControlBounds `
                            -Control $control `
                            -Bounds $bounds
                    }
                    $reviewForm.MinimumSize = $reviewForm.Size
                    # REVIEW DATA
                    $groups = Get-ReviewGroups `
                        -Duplicates $duplicates `
                        -Categories $ctx.Categories
                    $selection = @(Get-ReviewSelection `
                        -Duplicates $duplicates `
                        -Categories $ctx.DefaultSelection)
                    foreach ($path in $selection) {
                        if ([string]::IsNullOrWhiteSpace($path)) {
                            throw 'Default review selection contains an invalid file path.'
                        }
                        if (-not $duplicatesByPath.ContainsKey($path)) {
                            throw "Unknown default selection: $path"
                        }
                    }
                    $review = @{
                        Form = $reviewForm
                        Controls = $reviewControls
                        Layout = $layout
                        Messages = $ctx.Messages
                        Duplicates = $duplicates
                        ByPath = $duplicatesByPath
                        Categories = $ctx.Categories
                        DefaultSelection = $ctx.DefaultSelection
                        SameDirectorySelection = $ctx.SameDirectorySelection
                        Groups = $groups
                        Selection = $selection
                        AllowMove = $move
                        Updating = $true
                        Initialised = $false
                        Failed = $false
                        SelectionEvent = $ctx.ReviewSelectionEvent
                        ResizeEvent = $ctx.ResizeEvent
                    }
                    $reviewForm.Tag = $review
                    $reviewControls.Proceed.Enabled = $false
                    # REVIEW COLUMN CREATION
                    $availableWidth = [Math]::Max(
                        0,
                        $reviewControls.Details.ClientSize.Width -
                        [Windows.Forms.SystemInformation]::VerticalScrollBarWidth
                    )
                    $widths = @(Get-ReviewColumnWidths `
                        -AvailableWidth $availableWidth `
                        -Percentages @(
                            $layout.columns |
                                ForEach-Object { $_.width_percent }
                        ))
                    $reviewControls.Details.Columns.Clear()
                    for ($index = 0; $index -lt $layout.columns.Count; $index++) {
                        [void]$reviewControls.Details.Columns.Add(
                            $layout.columns[$index].text,
                            $widths[$index]
                        )
                    }
                    # REVIEW ITEM CREATION
                    $items = New-Object 'System.Collections.Generic.List[System.Windows.Forms.ListViewItem]'
                    foreach ($duplicate in $duplicates) {
                        $formattedSize = Format-ReviewSize `
                            -Bytes $duplicate.Size
                        $item = New-ReviewItem `
                            -Duplicate $duplicate `
                            -CategoryName $reviewControls[$duplicate.Category].Text `
                            -FormattedSize $formattedSize `
                            -Checked ($selection -contains $duplicate.Path)
                        if ($null -eq $item) {
                            throw "Unable to create review item: $($duplicate.Path)"
                        }
                        if ($item -isnot [Windows.Forms.ListViewItem]) {
                            throw "Invalid review item: $($duplicate.Path)"
                        }
                        $item.Tag = $duplicate
                        $items.Add($item)
                    }
                    Set-ReviewDetails `
                        -List $reviewControls.Details `
                        -Items $items.ToArray()
                    # REVIEW SUMMARY
                    $selectedItems = @(Get-SelectedDuplicates `
                        -Duplicates $duplicates `
                        -SelectedPaths $selection)
                    $statistics = Get-ReviewStatistics `
                        -Duplicates $duplicates `
                        -Selected $selectedItems
                    $formattedSize = Format-ReviewSize `
                        -Bytes $statistics.SelectedBytes
                    $reviewControls.Total.Text = 'Duplicates: {0:N0}' -f $statistics.TotalCount
                    $reviewControls.Selected.Text = 'Selected: {0:N0}' -f $statistics.SelectedCount
                    $reviewControls.Data.Text = "Selected data: $formattedSize"
                    $reviewControls.Summary.Text = 'Move {0:N0} files and leave the remaining {1:N0} candidates untouched.' -f $statistics.SelectedCount, $statistics.RemainingCount
                    # CATEGORY STATISTICS
                    foreach ($category in $ctx.Categories) {
                        $members = @($groups[$category])
                        $statistics = Get-CategoryStatistics `
                            -Members $members `
                            -SelectedPaths $selection
                        $formattedSize = Format-ReviewSize `
                            -Bytes $statistics.TotalBytes
                        $reviewControls[($category + 'Count')].Text = '{0:N0} files | {1}' -f $statistics.TotalCount, $formattedSize
                        $reviewControls[$category].Enabled = (
                            $statistics.TotalCount -gt 0
                        )
                        $reviewControls[$category].CheckState = $statistics.CheckState
                        $reviewControls[($category + 'Action')].Text = if ($statistics.SelectedCount -eq 0) {
                            'Keep'
                        }
                        elseif ($statistics.SelectedCount -eq $statistics.TotalCount) {
                            'Move'
                        }
                        else {
                            "Move $($statistics.SelectedCount)"
                        }
                    }
                    # REVIEW DIALOG SETTINGS
                    $reviewControls.Proceed.DialogResult = 'OK'
                    $reviewControls.Cancel.DialogResult = 'Cancel'
                    $reviewForm.CancelButton = $reviewControls.Cancel
                    if (-not $move) {
                        $reviewControls.Proceed.Visible = $false
                        $reviewControls.Cancel.Text = 'Close'
                    }
                    # REVIEW INITIALISATION EVENT
                    $reviewForm.Add_Shown({
                        param($sender, $eventArgs)
                        $ErrorActionPreference = 'Stop'
                        $review = $sender.Tag
                        if ($null -eq $review -or $review.Initialised) {
                            return
                        }
                        $review.Updating = $true
                        try {
                            # VALIDATE NATIVE LIST ITEMS
                            foreach ($item in $review.Controls.Details.Items) {
                                if ($null -eq $item.Tag) {
                                    throw 'Review list item is missing its duplicate record.'
                                }
                                $path = [string]$item.Tag.Path
                                if ([string]::IsNullOrWhiteSpace($path)) {
                                    throw 'Review list item is missing its file path.'
                                }
                                if (-not $review.ByPath.ContainsKey($path)) {
                                    throw "Unknown review list item: $path"
                                }
                            }
                            # SYNCHRONISE INITIAL CHECKBOX STATES
                            Set-ReviewItemSelection `
                                -List $review.Controls.Details `
                                -SelectedPaths $review.Selection
                            # REGISTER REVIEW EVENTS
                            foreach ($category in $review.Categories) {
                                $review.Controls[$category].Add_Click(
                                    $review.SelectionEvent
                                )
                            }
                            $review.Controls.Details.Add_ItemChecked(
                                $review.SelectionEvent
                            )
                            $review.Controls.Obvious.Add_Click(
                                $review.SelectionEvent
                            )
                            $review.Controls.SameDirectory.Add_Click(
                                $review.SelectionEvent
                            )
                            $review.Controls.Clear.Add_Click(
                                $review.SelectionEvent
                            )
                            $sender.Add_Resize($review.ResizeEvent)
                            $review.Initialised = $true
                            $review.Controls.Proceed.Enabled = (
                                $review.AllowMove -and
                                $review.Selection.Count -gt 0
                            )
                        }
                        catch {
                            $review.Failed = $true
                            $review.Controls.Proceed.Enabled = $false
                            $errorMessage = @(
                                $_.Exception.Message
                                $_.InvocationInfo.PositionMessage
                                $_.ScriptStackTrace
                            ) -join "`r`n"
                            Show-Error `
                                -Owner $sender `
                                -Message $errorMessage `
                                -Title $review.Messages.ReviewErrorTitle
                        }
                        finally {
                            $review.Updating = $false
                        }
                    })
                    # REVIEW CLOSING EVENT
                    $reviewForm.Add_FormClosing({
                        param($sender, $eventArgs)
                        $review = $sender.Tag
                        if ($sender.DialogResult -eq 'OK') {
                            if ($null -eq $review -or
                                -not $review.Initialised -or
                                $review.Updating -or
                                $review.Failed -or
                                -not $review.AllowMove -or
                                $review.Selection.Count -eq 0) {
                                $eventArgs.Cancel = $true
                            }
                        }
                    })
                    # DISPLAY REVIEW
                    $reviewForm.ResumeLayout($true)
                    $result = $reviewForm.ShowDialog($ctx.Form)
                    if ($review.Failed) {
                        throw 'Duplicate review failed. No files have been moved.'
                    }
                    if ($result -eq 'OK' -and
                        $move -and
                        $review.Initialised -and
                        -not $review.Failed) {
                        $selected = @(Get-SelectedDuplicates `
                            -Duplicates $duplicates `
                            -SelectedPaths $review.Selection)
                        if ($selected.Count -ne $review.Selection.Count) {
                            throw 'Review selection does not match duplicate records.'
                        }
                    }
                    $reviewForm.Tag = $null
                    $reviewForm.Dispose()
                    $reviewForm = $null
                }
                # CHECK REVIEW RESULT
                if ($move -and
                    $duplicates.Count -gt 0 -and
                    $selected.Count -eq 0) {
                    $controls.Status.Text = $ctx.Messages.Cancelled
                    $line = Format-LogMessage `
                        -Message $ctx.Messages.Cancelled `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    Write-LogMessage -Writer $writer -Message $line
                    $controls.Log.AppendText("$line`r`n")
                    return
                }
                # FILE MOVEMENT
                if ($move -and $selected.Count -gt 0) {
                    $plan = @(Resolve-DuplicateSelection `
                        -Duplicates $duplicates `
                        -Selected $selected)
                    $confirmed = Show-Confirmation `
                        -Owner $ctx.Form `
                        -Message ($ctx.Messages.Confirmation -f $plan.Count) `
                        -Title $ctx.Form.Text
                    if (-not $confirmed) {
                        $controls.Status.Text = $ctx.Messages.Cancelled
                        $line = Format-LogMessage `
                            -Message $ctx.Messages.Cancelled `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                        return
                    }
                    $controls.Status.Text = $ctx.Messages.Moving
                    $controls.Status.Refresh()
                    $controls.Progress.Value = $controls.Progress.Minimum
                    $moved = New-Object 'System.Collections.Generic.List[object]'
                    $movedSourcePaths = New-Object 'System.Collections.Generic.List[string]'
                    $archivedFilePaths = New-Object 'System.Collections.Generic.List[string]'
                    $createdDestinationDirectories = @{}
                    $manifestEntries = New-Object 'System.Collections.Generic.List[object]'
                    Assert-RestorePath -Path $paths.Destination
                    [void][IO.Directory]::CreateDirectory($paths.Destination)
                    $manifestPath = New-RestoreManifestPath `
                        -Directory $paths.Destination
                    $done = 0
                    foreach ($duplicate in $plan) {
                        # VERIFY SOURCE AND RETAINED PATHS
                        Assert-SafePath -Path $duplicate.Path
                        Assert-SafePath -Path $duplicate.Retained
                        # VERIFY CURRENT FILE CONTENTS
                        $sourceHash = Get-FileSHA256 `
                            -Path $duplicate.Path
                        $retainedHash = Get-FileSHA256 `
                            -Path $duplicate.Retained
                        if ($sourceHash -ne $duplicate.Hash -or
                            $retainedHash -ne $duplicate.Hash) {
                            throw "File changed after scan: $($duplicate.Path)"
                        }
                        $identical = Test-FileContents `
                            -First $duplicate.Path `
                            -Second $duplicate.Retained
                        if (-not $identical) {
                            throw "File contents changed: $($duplicate.Path)"
                        }
                        # CONSTRUCT DESTINATION
                        $target = Get-DuplicateDestinationPath `
                            -Path $duplicate.Path `
                            -Source $paths.Source `
                            -Destination $paths.Destination
                        $parent = Split-Path -Parent $target
                        Assert-SafePath -Path $parent
                        # IDENTIFY NEW DESTINATION DIRECTORIES
                        $affectedDirectories = @(Get-AffectedDirectories `
                            -Root $paths.Destination `
                            -FilePaths @($target))
                        $newDirectories = @(
                            foreach ($directory in $affectedDirectories) {
                                if (-not (Test-Path `
                                    -LiteralPath $directory `
                                    -ErrorAction Stop)) {
                                    $directory
                                }
                            }
                        )
                        # CREATE DESTINATION DIRECTORY
                        [void][IO.Directory]::CreateDirectory($parent)
                        foreach ($directory in $newDirectories) {
                            if (Test-Path `
                                -LiteralPath $directory `
                                -PathType Container `
                                -ErrorAction Stop) {
                                $createdDestinationDirectories[$directory] = $true
                            }
                        }
                        $target = Get-AvailableDestinationPath `
                            -Path $target
                        Assert-SafePath -Path $target
                        # RECORD RECOVERY MAPPING BEFORE MOVEMENT
                        Assert-RestorePath -Path $target
                        $fileInfo = Get-Item `
                            -LiteralPath $duplicate.Path `
                            -Force `
                            -ErrorAction Stop
                        $manifestEntry = New-RestoreManifestEntry `
                            -OriginalPath $duplicate.Path `
                            -StoredPath $target `
                            -Hash $duplicate.Hash `
                            -Size $fileInfo.Length `
                            -StorageType File
                        $manifestEntries.Add($manifestEntry)
                        $manifest = New-RestoreManifest `
                            -Source $paths.Source `
                            -Destination $paths.Destination `
                            -Entries $manifestEntries.ToArray()
                        Assert-RestorePath -Path $manifestPath
                        [void](Save-RestoreManifest `
                            -Path $manifestPath `
                            -Manifest $manifest)
                        # MOVE VERIFIED FILE
                        $result = Move-DuplicateFile `
                            -Path $duplicate.Path `
                            -Destination $target `
                            -Hash $duplicate.Hash
                        $moved.Add($result)
                        $movedSourcePaths.Add($duplicate.Path)
                        $line = Format-LogMessage `
                            -Message "Moved: $($duplicate.Path) -> $target" `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                        $done++
                        $value = Get-ProgressValue `
                            -Done $done `
                            -Total $plan.Count `
                            -Maximum $controls.Progress.Maximum
                        Set-ProgressDisplay `
                            -ProgressBar $controls.Progress `
                            -Value $value
                        $controls.Status.Text = "$done / $($plan.Count) files moved"
                        $controls.Status.Refresh()
                    }
                    $line = Format-LogMessage `
                        -Message "[OK] Total duplicate files moved: $($moved.Count)" `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    Write-LogMessage -Writer $writer -Message $line
                    $controls.Log.AppendText("$line`r`n")
                    # CLEANUP AFFECTED SOURCE DIRECTORIES
                    $controls.Status.Text = $ctx.Messages.Cleaning
                    $controls.Status.Refresh()
                    $sourceDirectories = @(Get-AffectedDirectories `
                        -Root $paths.Source `
                        -FilePaths $movedSourcePaths.ToArray())
                    $removedSourceDirectories = 0
                    foreach ($directory in $sourceDirectories) {
                        $removed = Remove-EmptyDirectory `
                            -Path $directory `
                            -Root $paths.Source
                        if ($removed) {
                            $removedSourceDirectories++
                            $line = Format-LogMessage `
                                -Message "Removed empty source directory: $directory" `
                                -TimestampFormat $ctx.LogSettings.TimestampFormat
                            Write-LogMessage -Writer $writer -Message $line
                            $controls.Log.AppendText("$line`r`n")
                        }
                    }
                    $line = Format-LogMessage `
                        -Message "[OK] Empty source directories removed: $removedSourceDirectories" `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    Write-LogMessage -Writer $writer -Message $line
                    $controls.Log.AppendText("$line`r`n")
                    # ARCHIVE CREATION
                    if ($settings.compress_removed_files -and
                        $moved.Count -gt 0) {
                        $controls.Status.Text = $ctx.Messages.Compressing
                        $controls.Status.Refresh()
                        $archivePath = Get-ArchivePath `
                            -Destination $paths.Destination `
                            -Name $settings.archive_name
                        Assert-SafePath -Path $archivePath
                        $entries = @(Get-ArchiveEntries `
                            -Files $moved.ToArray() `
                            -Destination $paths.Destination)
                        foreach ($entry in $entries) {
                            Assert-SafePath -Path $entry.Path
                        }
                        $archive = Compress-RemovedFiles `
                            -Entries $entries `
                            -Path $archivePath
                        # LOCK ARCHIVE AGAINST MODIFICATION
                        $archiveLock = [IO.File]::Open(
                            $archive.FullName,
                            [IO.FileMode]::Open,
                            [IO.FileAccess]::Read,
                            [IO.FileShare]::Read
                        )
                        # VERIFY ARCHIVE
                        $verified = Test-ArchiveContents `
                            -Path $archive.FullName `
                            -Entries $entries
                        if (-not $verified) {
                            throw 'Archive verification failed.'
                        }
                        $line = Format-LogMessage `
                            -Message "Verified archive: $($archive.FullName)" `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                        # VERIFY MOVED FILES BEFORE CLEANUP
                        foreach ($entry in $entries) {
                            Assert-SafePath -Path $entry.Path
                            $hash = Get-FileSHA256 -Path $entry.Path
                            if ($hash -ne $entry.Hash) {
                                throw "Moved file changed: $($entry.Path)"
                            }
                        }
                        # PERSIST VERIFIED ARCHIVE MAPPING
                        $archiveEntriesByPath = @{}
                        foreach ($entry in $entries) {
                            $archiveEntriesByPath[$entry.Path] = $entry
                        }
                        $archiveManifestEntries = @(
                            foreach ($record in $manifestEntries) {
                                if (-not $archiveEntriesByPath.ContainsKey(
                                    $record.StoredPath
                                )) {
                                    throw "Missing archive mapping: $($record.StoredPath)"
                                }
                                $archiveEntry = $archiveEntriesByPath[$record.StoredPath]
                                New-RestoreManifestEntry `
                                    -OriginalPath $record.OriginalPath `
                                    -StoredPath $archive.FullName `
                                    -Hash $record.Hash `
                                    -Size $record.Size `
                                    -StorageType Archive `
                                    -ArchiveEntry $archiveEntry.EntryName
                            }
                        )
                        $manifest = New-RestoreManifest `
                            -Source $paths.Source `
                            -Destination $paths.Destination `
                            -Entries $archiveManifestEntries
                        Assert-RestorePath -Path $manifestPath
                        [void](Save-RestoreManifest `
                            -Path $manifestPath `
                            -Manifest $manifest)
                        # CLEANUP VERIFIED ARCHIVED FILES
                        foreach ($entry in $entries) {
                            Assert-SafePath -Path $entry.Path
                            $hash = Get-FileSHA256 -Path $entry.Path
                            if ($hash -ne $entry.Hash) {
                                throw "Moved file changed: $($entry.Path)"
                            }
                            Remove-Item `
                                -LiteralPath $entry.Path `
                                -Force `
                                -ErrorAction Stop
                            $archivedFilePaths.Add($entry.Path)
                            $line = Format-LogMessage `
                                -Message "Cleaned up verified archived file: $($entry.Path)" `
                                -TimestampFormat $ctx.LogSettings.TimestampFormat
                            Write-LogMessage -Writer $writer -Message $line
                            $controls.Log.AppendText("$line`r`n")
                        }
                        # CLEANUP AFFECTED DESTINATION DIRECTORIES
                        $controls.Status.Text = $ctx.Messages.Cleaning
                        $controls.Status.Refresh()
                        $destinationDirectories = @(Get-AffectedDirectories `
                            -Root $paths.Destination `
                            -FilePaths $archivedFilePaths.ToArray())
                        $removedDestinationDirectories = 0
                        foreach ($directory in $destinationDirectories) {
                            if (-not $createdDestinationDirectories.ContainsKey($directory)) {
                                continue
                            }
                            $removed = Remove-EmptyDirectory `
                                -Path $directory `
                                -Root $paths.Destination
                            if ($removed) {
                                $removedDestinationDirectories++
                                $line = Format-LogMessage `
                                    -Message "Removed empty destination directory: $directory" `
                                    -TimestampFormat $ctx.LogSettings.TimestampFormat
                                Write-LogMessage -Writer $writer -Message $line
                                $controls.Log.AppendText("$line`r`n")
                            }
                        }
                        $line = Format-LogMessage `
                            -Message "[OK] Empty destination directories removed: $removedDestinationDirectories" `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                        $archiveLock.Dispose()
                        $archiveLock = $null
                        $line = Format-LogMessage `
                            -Message 'Verified archived copies cleaned up.' `
                            -TimestampFormat $ctx.LogSettings.TimestampFormat
                        Write-LogMessage -Writer $writer -Message $line
                        $controls.Log.AppendText("$line`r`n")
                    }
                }
                # JOB COMPLETION
                $controls.Progress.Value = $controls.Progress.Maximum
                $controls.Status.Text = $ctx.Messages.Completed
                $line = Format-LogMessage `
                    -Message $ctx.Messages.Completed `
                    -TimestampFormat $ctx.LogSettings.TimestampFormat
                Write-LogMessage -Writer $writer -Message $line
                $controls.Log.AppendText("$line`r`n")
            }
            catch {
                $errorMessage = @(
                    $_.Exception.Message
                    $_.InvocationInfo.PositionMessage
                    $_.ScriptStackTrace
                ) -join "`r`n"
                try {
                    $line = Format-LogMessage `
                        -Message "[ERROR] $errorMessage" `
                        -TimestampFormat $ctx.LogSettings.TimestampFormat
                    if ($writer) {
                        Write-LogMessage -Writer $writer -Message $line
                    }
                    $controls.Log.AppendText("$line`r`n")
                }
                catch {
                    $controls.Log.AppendText("[ERROR] Cannot write log: $($_.Exception.Message)`r`n")
                }
                $controls.Status.Text = $ctx.Messages.Failed
                Show-Error `
                    -Owner $ctx.Form `
                    -Message $errorMessage `
                    -Title $ctx.Messages.ErrorTitle
            }
            finally {
                if ($archiveLock) {
                    $archiveLock.Dispose()
                }
                if ($reviewForm) {
                    $reviewForm.Tag = $null
                    $reviewForm.Dispose()
                }
                if ($writer) {
                    try {
                        Close-LogFile -Writer $writer
                    }
                    catch {
                        $controls.Status.Text = $ctx.Messages.Failed
                        Show-Error `
                            -Owner $ctx.Form `
                            -Message $_.Exception.Message `
                            -Title $ctx.Messages.ErrorTitle
                    }
                }
                $ctx.Busy = $false
                Set-ControlsEnabled `
                    -Controls $ctx.JobControls `
                    -Enabled $true
                $controls.ArchiveName.Enabled = $controls.Compress.Checked
            }
        }
        # REGISTER JOB EVENTS
        $controls.Scan.Add_Click($jobEvent)
        $controls.Run.Add_Click($jobEvent)
        $controls.Restore.Add_Click($jobEvent)
        # APPLICATION CLOSE EVENTS
        $controls.Close.Add_Click({
            param($sender, $eventArgs)
            $sender.FindForm().Close()
        })
        $form.Add_FormClosing({
            param($sender, $eventArgs)
            if ($sender.Tag.Busy) {
                $eventArgs.Cancel = $true
            }
        })
        # DISPLAY MAIN WINDOW
        [void]$form.ShowDialog()
    }
    catch {
        $message = @(
            $_.Exception.Message
            $_.InvocationInfo.PositionMessage
            $_.ScriptStackTrace
        ) -join "`r`n"
        if ('System.Windows.Forms.MessageBox' -as [type]) {
            [void][Windows.Forms.MessageBox]::Show(
                $message,
                $MESSAGES.ErrorTitle,
                'OK',
                'Error'
            )
        }
        else {
            Write-Error $message
        }
    }
    finally {
        if ($form) {
            $form.Tag = $null
            $form.Dispose()
        }
    }
}


# ==================================================
# EXECUTION
# ==================================================

Main