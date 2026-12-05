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
    Cancelled = 'Cancelled; no files moved.'
    Completed = 'Completed successfully'
    Failed = 'Stopped with error; review log and destination.'
    Saved = 'Settings saved'
    ErrorTitle = 'Error'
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
            $review = $sender.FindForm().Tag
            if ($review.Updating) {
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
                        if ($null -eq $eventArgs.Item.Tag) {
                            return
                        }
                        $selection = @{}
                        foreach ($path in $review.Selection) {
                            $selection[$path] = $true
                        }
                        $path = $eventArgs.Item.Tag.Path
                        if ($eventArgs.Item.Checked) {
                            $selection[$path] = $true
                        }
                        else {
                            $selection.Remove($path)
                        }
                        $review.Selection = @($selection.Keys)
                    }
                    default {
                        if ($review.Categories -contains $sender.Name) {
                            $review.Selection = @(Get-CategorySelection `
                                -Members $review.Groups[$sender.Name] `
                                -SelectedPaths $review.Selection)
                        }
                    }
                }
                Set-ReviewItemSelection `
                    -List $review.Controls.Details `
                    -SelectedPaths $review.Selection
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
                foreach ($category in $review.Categories) {
                    $statistics = Get-CategoryStatistics `
                        -Members $review.Groups[$category] `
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
                $review.Controls.Proceed.Enabled = $false
                Show-Error `
                    -Owner $sender.FindForm() `
                    -Message $_.Exception.Message `
                    -Title 'Review error'
            }
            finally {
                $review.Updating = $false
            }
        }
        $context.ReviewSelectionEvent = $reviewSelectionEvent
        # SCAN AND RUN EVENTS
        $jobEvent = {
            param($sender, $eventArgs)
            $ErrorActionPreference = 'Stop'
            $ctx = $sender.FindForm().Tag
            if ($ctx.Busy) {
                return
            }
            $ctx.Busy = $true
            $move = $sender.Name -eq 'Run'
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
                $mode = if ($move) {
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
                $duplicates = New-Object 'System.Collections.Generic.List[object]'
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
                            foreach ($verified in $verifiedGroups) {
                                $identical = Test-FileContents `
                                    -First $verified[0].FullName `
                                    -Second $file.FullName
                                if ($identical) {
                                    $matched = $verified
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
                        foreach ($verified in $verifiedGroups) {
                            if ($verified.Count -lt 2) {
                                continue
                            }
                            $originalNames = @{}
                            foreach ($file in $verified) {
                                $originalName = Get-CopyOriginalName `
                                    -Name $file.Name
                                $originalNames[$file.FullName] = $originalName
                            }
                            $candidates = @(New-DuplicateCandidates `
                                -Files $verified.ToArray() `
                                -Hash $hashGroup.Name `
                                -KeepOldest $settings.remove_latest_creation_date `
                                -OriginalNames $originalNames)
                            foreach ($duplicate in $candidates) {
                                $duplicates.Add($duplicate)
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
                $duplicates = @($duplicates.ToArray())
                $line = Format-LogMessage `
                    -Message "[OK] Total duplicate files found: $($duplicates.Count)" `
                    -TimestampFormat $ctx.LogSettings.TimestampFormat
                Write-LogMessage -Writer $writer -Message $line
                $controls.Log.AppendText("$line`r`n")
                $controls.Progress.Value = $controls.Progress.Maximum
                # DUPLICATE REVIEW
                $selected = @()
                if ($duplicates.Count -gt 0) {
                    $controls.Status.Text = $ctx.Messages.Reviewing
                    $controls.Status.Refresh()
                    $layout = $ctx.ReviewLayout
                    $reviewForm = New-ApplicationForm `
                        -Settings $layout.form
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
                    $review = @{
                        Form = $reviewForm
                        Controls = $reviewControls
                        Layout = $layout
                        Duplicates = $duplicates
                        Categories = $ctx.Categories
                        DefaultSelection = $ctx.DefaultSelection
                        SameDirectorySelection = $ctx.SameDirectorySelection
                        Groups = $groups
                        Selection = $selection
                        AllowMove = $move
                        Updating = $true
                    }
                    $reviewForm.Tag = $review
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
                    $reviewControls.Proceed.Enabled = (
                        $move -and $statistics.SelectedCount -gt 0
                    )
                    # CATEGORY STATISTICS
                    foreach ($category in $ctx.Categories) {
                        $statistics = Get-CategoryStatistics `
                            -Members $groups[$category] `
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
                        $reviewControls[$category].Add_Click(
                            $ctx.ReviewSelectionEvent
                        )
                    }
                    # REVIEW EVENTS
                    $reviewControls.Details.Add_ItemChecked(
                        $ctx.ReviewSelectionEvent
                    )
                    $reviewControls.Obvious.Add_Click(
                        $ctx.ReviewSelectionEvent
                    )
                    $reviewControls.SameDirectory.Add_Click(
                        $ctx.ReviewSelectionEvent
                    )
                    $reviewControls.Clear.Add_Click(
                        $ctx.ReviewSelectionEvent
                    )
                    $reviewForm.Add_Resize($ctx.ResizeEvent)
                    $reviewControls.Proceed.DialogResult = 'OK'
                    $reviewControls.Cancel.DialogResult = 'Cancel'
                    $reviewForm.CancelButton = $reviewControls.Cancel
                    if (-not $move) {
                        $reviewControls.Proceed.Visible = $false
                        $reviewControls.Cancel.Text = 'Close'
                    }
                    $review.Updating = $false
                    # DISPLAY REVIEW
                    $result = $reviewForm.ShowDialog($ctx.Form)
                    if ($result -eq 'OK' -and $move) {
                        $selected = @(Get-SelectedDuplicates `
                            -Duplicates $duplicates `
                            -SelectedPaths $review.Selection)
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
                        [void][IO.Directory]::CreateDirectory($parent)
                        $target = Get-AvailableDestinationPath `
                            -Path $target
                        Assert-SafePath -Path $target
                        # MOVE VERIFIED FILE
                        $result = Move-DuplicateFile `
                            -Path $duplicate.Path `
                            -Destination $target `
                            -Hash $duplicate.Hash
                        $moved.Add($result)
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
                            $line = Format-LogMessage `
                                -Message "Cleaned up verified archived file: $($entry.Path)" `
                                -TimestampFormat $ctx.LogSettings.TimestampFormat
                            Write-LogMessage `
                                -Writer $writer `
                                -Message $line
                            $controls.Log.AppendText("$line`r`n")
                        }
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
                $errorMessage = $_.Exception.Message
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
        $message = $_.Exception.Message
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