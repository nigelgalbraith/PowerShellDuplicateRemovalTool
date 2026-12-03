Import-Module (Join-Path $PSScriptRoot 'FormUtils.psm1')
Import-Module (Join-Path $PSScriptRoot 'ConfigUtils.psm1')

function Format-ReviewSize([long]$Bytes) {
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N2} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N2} KB' -f ($Bytes / 1KB)) }
    return "$Bytes bytes"
}

function Update-ReviewSummary($Context) {
    $selected = @($Context.Duplicates | Where-Object { $Context.Selection.Contains($_.Path) })
    $bytes = [long]($selected | Measure-Object -Property Size -Sum).Sum
    $Context.Controls.Selected.Text = 'Selected: {0:N0}' -f $selected.Count
    $Context.Controls.Data.Text = 'Selected data: ' + (Format-ReviewSize $bytes)
    $Context.Controls.Summary.Text = 'Move {0:N0} files and leave the remaining {1:N0} candidates untouched.' -f $selected.Count, ($Context.Duplicates.Count - $selected.Count)
    $Context.Controls.Proceed.Enabled = $Context.AllowMove -and $selected.Count -gt 0
    $Context.Updating = $true
    try {
        foreach ($category in $Context.Categories) {
            $members = $Context.Groups[$category]
            $count = @($members | Where-Object { $Context.Selection.Contains($_.Path) }).Count
            $check = $Context.Controls[$category]
            $check.CheckState = if (!$count) { 'Unchecked' } elseif ($count -eq $members.Count) { 'Checked' } else { 'Indeterminate' }
            $Context.Controls[($category + 'Action')].Text = if (!$count) { 'Keep' } elseif ($count -eq $members.Count) { 'Move' } else { "Move $count" }
        }
    } finally { $Context.Updating = $false }
}

function Set-ReviewSelection($Context, $Categories) {
    $Context.Updating = $true
    try {
        $Context.Selection.Clear()
        foreach ($duplicate in $Context.Duplicates) {
            if ($Categories -contains $duplicate.Category) { [void]$Context.Selection.Add($duplicate.Path) }
        }
        foreach ($item in $Context.Controls.Details.Items) { $item.Checked = $Context.Selection.Contains($item.Tag.Path) }
    } finally { $Context.Updating = $false }
    Update-ReviewSummary $Context
}

function Show-DuplicateReview($Owner, $Duplicates, $LayoutPath, [bool]$AllowMove) {
    $layout = Import-JsonFile $LayoutPath
    $form = New-ApplicationForm $layout.form
    try {
        $controls = Initialize-Controls $form $layout.controls
        $categories = @('SameDirectoryCopy','SameDirectoryOther','CrossDirectorySameName','CrossDirectoryOther')
        $groups = @{}
        $context = @{ Controls=$controls; Duplicates=@($Duplicates); Categories=$categories; Groups=$groups; AllowMove=$AllowMove; Updating=$false; Selection=(New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)) }
        $form.Tag = $context
        foreach ($control in $controls.Values) { $control.Tag = $context }
        $controls.Total.Text = 'Duplicates: {0:N0}' -f $Duplicates.Count
        foreach ($category in $categories) {
            $groups[$category] = @($Duplicates | Where-Object Category -eq $category)
            $check = $controls[$category]
            $bytes = [long]($groups[$category] | Measure-Object -Property Size -Sum).Sum
            $controls[($category + 'Count')].Text = '{0:N0} files | {1}' -f $groups[$category].Count, (Format-ReviewSize $bytes)
            $check.Enabled = $groups[$category].Count -gt 0
            $check.Add_Click({
                param($sender,$e)
                $ctx = $sender.Tag
                if ($ctx.Updating) { return }
                $members = $ctx.Groups[$sender.Name]
                $all = @($members | Where-Object { $ctx.Selection.Contains($_.Path) }).Count -eq $members.Count
                $ctx.Updating = $true
                try {
                    foreach ($d in $members) {
                        if ($all) { [void]$ctx.Selection.Remove($d.Path) } else { [void]$ctx.Selection.Add($d.Path) }
                    }
                    foreach ($item in $ctx.Controls.Details.Items) { $item.Checked = $ctx.Selection.Contains($item.Tag.Path) }
                } finally { $ctx.Updating = $false }
                Update-ReviewSummary $ctx
            })
        }
        $details = $controls.Details
        foreach ($column in $layout.columns) { [void]$details.Columns.Add($column.text, $column.width) }
        $details.BeginUpdate()
        try {
            foreach ($d in $Duplicates) {
                $item = New-Object Windows.Forms.ListViewItem($d.Path)
                [void]$item.SubItems.Add($controls[$d.Category].Text)
                [void]$item.SubItems.Add((Format-ReviewSize $d.Size))
                [void]$item.SubItems.Add($d.Retained)
                $item.Tag = $d
                [void]$details.Items.Add($item)
            }
        } finally { $details.EndUpdate() }
        $details.Add_ItemChecked({
            param($sender,$e)
            $ctx = $sender.Tag
            if ($ctx.Updating -or !$e.Item.Tag) { return }
            if ($e.Item.Checked) { [void]$ctx.Selection.Add($e.Item.Tag.Path) } else { [void]$ctx.Selection.Remove($e.Item.Tag.Path) }
            Update-ReviewSummary $ctx
        })
        $controls.Obvious.Add_Click({ param($sender,$e) Set-ReviewSelection $sender.Tag @('SameDirectoryCopy') })
        $controls.SameDirectory.Add_Click({ param($sender,$e) Set-ReviewSelection $sender.Tag @('SameDirectoryCopy','SameDirectoryOther') })
        $controls.Clear.Add_Click({ param($sender,$e) Set-ReviewSelection $sender.Tag @() })
        $controls.Proceed.DialogResult = 'OK'
        $controls.Cancel.DialogResult = 'Cancel'
        $form.CancelButton = $controls.Cancel
        if (!$AllowMove) { $controls.Cancel.Text = 'Close'; $controls.Proceed.Visible = $false }
        Set-ReviewSelection $context @('SameDirectoryCopy')
        if ($form.ShowDialog($Owner) -eq 'OK' -and $AllowMove) {
            $Duplicates | Where-Object { $context.Selection.Contains($_.Path) }
        }
    } finally { $form.Dispose() }
}

Export-ModuleMember -Function Show-DuplicateReview
