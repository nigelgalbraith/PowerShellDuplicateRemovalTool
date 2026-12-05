#requires -Version 5.1

# ==================================================
# FILE SIZE FORMATTING
# ==================================================

function Format-ReviewSize {
    param(
        [Parameter(Mandatory)]
        [long]$Bytes
    )
    if ($Bytes -ge 1GB) {
        return ('{0:N2} GB' -f ($Bytes / 1GB))
    }
    if ($Bytes -ge 1MB) {
        return ('{0:N2} MB' -f ($Bytes / 1MB))
    }
    if ($Bytes -ge 1KB) {
        return ('{0:N2} KB' -f ($Bytes / 1KB))
    }
    return "$Bytes bytes"
}


# ==================================================
# REVIEW GROUPING
# ==================================================

function Get-ReviewGroups {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Duplicates,
        [Parameter(Mandatory)]
        [string[]]$Categories
    )
    $groups = @{}
    foreach ($category in $Categories) {
        $groups[$category] = @(
            $Duplicates | Where-Object Category -eq $category
        )
    }
    return $groups
}


# ==================================================
# REVIEW SELECTION
# ==================================================

function Get-ReviewSelection {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Duplicates,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$Categories
    )
    foreach ($duplicate in $Duplicates) {
        if ($Categories -contains $duplicate.Category) {
            $duplicate.Path
        }
    }
}


function Get-SelectedDuplicates {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Duplicates,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$SelectedPaths
    )
    $selection = @{}
    foreach ($path in $SelectedPaths) {
        $selection[$path] = $true
    }
    foreach ($duplicate in $Duplicates) {
        if ($selection.ContainsKey($duplicate.Path)) {
            $duplicate
        }
    }
}


function Get-CategorySelection {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Members,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$SelectedPaths
    )
    $selection = @{}
    foreach ($path in $SelectedPaths) {
        $selection[$path] = $true
    }
    $selectedCount = 0
    foreach ($member in $Members) {
        if ($selection.ContainsKey($member.Path)) {
            $selectedCount++
        }
    }
    $allSelected = $Members.Count -gt 0 -and
        $selectedCount -eq $Members.Count
    foreach ($member in $Members) {
        if ($allSelected) {
            $selection.Remove($member.Path)
        }
        else {
            $selection[$member.Path] = $true
        }
    }
    $selection.Keys
}


# ==================================================
# REVIEW STATISTICS
# ==================================================

function Get-ReviewStatistics {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Duplicates,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Selected
    )
    $bytes = [long]($Selected | Measure-Object -Property Size -Sum).Sum
    return [PSCustomObject]@{
        TotalCount = $Duplicates.Count
        SelectedCount = $Selected.Count
        RemainingCount = $Duplicates.Count - $Selected.Count
        SelectedBytes = $bytes
    }
}


function Get-CategoryStatistics {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Members,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$SelectedPaths
    )
    $selection = @{}
    foreach ($path in $SelectedPaths) {
        $selection[$path] = $true
    }
    $selectedCount = 0
    foreach ($member in $Members) {
        if ($selection.ContainsKey($member.Path)) {
            $selectedCount++
        }
    }
    $bytes = [long]($Members | Measure-Object -Property Size -Sum).Sum
    $checkState = if ($selectedCount -eq 0) {
        'Unchecked'
    }
    elseif ($selectedCount -eq $Members.Count) {
        'Checked'
    }
    else {
        'Indeterminate'
    }
    return [PSCustomObject]@{
        TotalCount = $Members.Count
        SelectedCount = $selectedCount
        TotalBytes = $bytes
        CheckState = $checkState
    }
}


# ==================================================
# REVIEW DETAILS CONSTRUCTION
# ==================================================

function New-ReviewItem {
    param(
        [Parameter(Mandatory)]
        [object]$Duplicate,
        [Parameter(Mandatory)]
        [string]$CategoryName,
        [Parameter(Mandatory)]
        [string]$FormattedSize,
        [Parameter(Mandatory)]
        [bool]$Checked
    )
    $item = New-Object Windows.Forms.ListViewItem(
        [string]$Duplicate.Path
    )
    [void]$item.SubItems.Add($CategoryName)
    [void]$item.SubItems.Add($FormattedSize)
    [void]$item.SubItems.Add([string]$Duplicate.Retained)
    $item.Tag = $Duplicate
    $item.Checked = $Checked
    return $item
}


# ==================================================
# REVIEW DETAILS DISPLAY
# ==================================================

function Set-ReviewDetails {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.ListView]$List,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Windows.Forms.ListViewItem[]]$Items
    )
    $List.BeginUpdate()
    try {
        $List.Items.Clear()
        if ($Items.Count -gt 0) {
            $List.Items.AddRange($Items)
        }
    }
    finally {
        $List.EndUpdate()
    }
}


function Set-ReviewItemSelection {
    param(
        [Parameter(Mandatory)]
        [System.Windows.Forms.ListView]$List,
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$SelectedPaths
    )
    $selection = @{}
    foreach ($path in $SelectedPaths) {
        $selection[$path] = $true
    }
    $List.BeginUpdate()
    try {
        foreach ($item in $List.Items) {
            $item.Checked = $selection.ContainsKey($item.Tag.Path)
        }
    }
    finally {
        $List.EndUpdate()
    }
}


# ==================================================
# REVIEW COLUMN SIZING
# ==================================================

function Get-ReviewColumnWidths {
    param(
        [Parameter(Mandatory)]
        [int]$AvailableWidth,
        [Parameter(Mandatory)]
        [double[]]$Percentages
    )
    if ($AvailableWidth -lt 0) {
        throw 'Invalid available column width.'
    }
    foreach ($percentage in $Percentages) {
        if ($percentage -le 0 -or $percentage -gt 100) {
            throw 'Invalid column percentage.'
        }
    }
    $total = ($Percentages | Measure-Object -Sum).Sum
    if ([Math]::Abs($total - 100) -gt 0.0001) {
        throw 'Column percentages must total 100.'
    }
    $remaining = $AvailableWidth
    for ($index = 0; $index -lt $Percentages.Count; $index++) {
        if ($index -eq $Percentages.Count - 1) {
            $width = $remaining
        }
        else {
            $width = [int][Math]::Floor(
                $AvailableWidth * $Percentages[$index] / 100
            )
            $width = [Math]::Min($width, $remaining)
        }
        $remaining -= $width
        $width
    }
}


# ==================================================
# MODULE EXPORTS
# ==================================================

Export-ModuleMember -Function @(
    'Format-ReviewSize'
    'Get-ReviewGroups'
    'Get-ReviewSelection'
    'Get-SelectedDuplicates'
    'Get-CategorySelection'
    'Get-ReviewStatistics'
    'Get-CategoryStatistics'
    'New-ReviewItem'
    'Set-ReviewDetails'
    'Set-ReviewItemSelection'
    'Get-ReviewColumnWidths'
)