# Keep login codes off the console, disk, command line and browser URL.
function New-RailweftCodeData([string]$Value) {
    $data = [Windows.Forms.DataObject]::new()
    $data.SetText($Value)
    foreach ($format in 'CanIncludeInClipboardHistory', 'CanUploadToCloudClipboard') {
        $data.SetData($format, [IO.MemoryStream]::new([byte[]]@(0,0,0,0)))
    }
    return $data
}

function Set-RailweftClipboardData($Data, [bool]$Persist) {
    [Windows.Forms.Clipboard]::SetDataObject($Data, $Persist, 5, 100)
}

function Copy-RailweftCode([string]$Value) {
    # Some Windows sessions allow the OLE data object but reject its persistent flush.
    foreach ($persist in $true, $false) {
        try {
            $data = New-RailweftCodeData $Value
            Set-RailweftClipboardData $data $persist
            return $true
        } catch {
            if ($persist) { Start-Sleep -Milliseconds 250 }
        }
    }
    return $false
}

function Clear-RailweftClipboard([string]$Value) {
    try {
        if ($Value -and [Windows.Forms.Clipboard]::GetText() -ceq $Value) {
            [Windows.Forms.Clipboard]::Clear()
        }
        return $true
    } catch { return $false }
}

function New-RailweftCodeWindow([string]$Value, [int]$Port) {
    $form = [Windows.Forms.Form]::new()
    $form.Text = "织轨 · 备用登录方式  |  127.0.0.1:$Port"
    $form.Tag = $Value
    $form.Font = [Drawing.Font]::new('Microsoft YaHei UI', 10)
    $form.AutoScaleMode = 'Dpi'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.TopMost = $true
    $form.BackColor = [Drawing.Color]::FromArgb(250,247,237)
    $form.ForeColor = [Drawing.Color]::FromArgb(11,45,58)
    $form.ClientSize = [Drawing.Size]::new(490,192)
    $form.StartPosition = 'Manual'
    $area = [Windows.Forms.Screen]::FromPoint([Windows.Forms.Cursor]::Position).WorkingArea
    $form.Location = [Drawing.Point]::new([Math]::Max($area.Left, $area.Right - $form.Width - 20),
                                         [Math]::Max($area.Top, $area.Bottom - $form.Height - 20))
    $help = [Windows.Forms.Label]::new()
    $help.SetBounds(16,14,460,30)
    $help.Text = '把下方按钮拖至本次管理页的「一次性登录码」框。'
    $drag = [Windows.Forms.Button]::new()
    $drag.SetBounds(16,48,278,40)
    $drag.Text = '按住这里拖入登录框'
    $drag.BackColor = [Drawing.Color]::FromArgb(0,105,101)
    $drag.ForeColor = [Drawing.Color]::White
    $drag.FlatStyle = 'Flat'
    $drag.Add_MouseDown({
        if ($_.Button -ne [Windows.Forms.MouseButtons]::Left) { return }
        try {
            $payload = New-RailweftCodeData ($this.FindForm().Tag)
            $null = $this.DoDragDrop($payload, [Windows.Forms.DragDropEffects]::Copy)
        } catch { $this.Text = '请点右侧按钮，手动输入' }
    })
    $reveal = [Windows.Forms.CheckBox]::new()
    $reveal.SetBounds(312,48,166,40)
    $reveal.Text = '显示登录码'
    $reveal.Add_CheckedChanged({
        $owner = $this.FindForm()
        $label = $owner.Controls['manual']
        if ($this.Checked) { $label.Text = $owner.Tag } else { $label.Text = '••••••••••••' }
    })
    $manual = [Windows.Forms.Label]::new()
    $manual.Name = 'manual'
    $manual.SetBounds(16,100,458,30)
    $manual.Font = [Drawing.Font]::new('Consolas', 11)
    $manual.Text = '••••••••••••'
    $hint = [Windows.Forms.Label]::new()
    $hint.SetBounds(16,138,460,50)
    $hint.Text = '无法拖放时，可显示后手动输入。请勿分享或截图。登录后关闭此小窗，保留启动器窗口。'
    $form.Controls.AddRange([Windows.Forms.Control[]]@($help,$drag,$reveal,$manual,$hint))
    $form.Add_Disposed({ $this.Tag = $null })
    return $form
}
