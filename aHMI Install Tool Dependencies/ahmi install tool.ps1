# check if admin. if not, restart as admin.
if (-not ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Start-Process powershell "-ExecutionPolicy Bypass -WindowStyle Maximized -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

# add external types
Add-Type -AssemblyName System.Windows.Forms

# configure powershell window
[Console]::BackgroundColor = 'Black'
[Console]::ForegroundColor = 'White'
[Console]::WindowTitle = "aHMI Automated Setup (Administrator)"
Clear-Host

# Create the form
$form = New-Object System.Windows.Forms.Form
$form.Text = "Choose an Option"
$form.Size = New-Object System.Drawing.Size(430,215)
$form.StartPosition = "CenterScreen"

# Add a label$label = New-Object System.Windows.Forms.Label
$label = New-Object System.Windows.Forms.Label
$label.Text = "Select an installation method:"
$label.Font = New-Object System.Drawing.Font("Calibri",12,[System.Drawing.FontStyle]::Bold)
$label.AutoSize = $true
$label.Location = New-Object System.Drawing.Point(20,20)
$form.Controls.Add($label)

# Define options
$options = @("aHMI for Development","aHMI for Viewing","Update aHMI","aHMI on HMI","aHMI on PLC","aHMI Client")
$xPos = 20
$yPos = 60

# create buttons with confirmation popup on click
$selection = $null
foreach ($opt in $options) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $opt
    $btn.Font = New-Object System.Drawing.Font("Calibri",10,[System.Drawing.FontStyle]::Bold)
    $btn.Size = New-Object System.Drawing.Size(120,40)
    $btn.Location = New-Object System.Drawing.Point($xPos,$yPos)

    $handler = [scriptblock]::Create(@"
        `$result = [System.Windows.Forms.MessageBox]::Show(
            'You have selected $opt, is this correct?',
            'Selection Confirmation',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if (`$result -eq [System.Windows.Forms.DialogResult]::Yes) {
            `$script:selection = '$opt'
            `$form.Close()
        }
"@)

    $btn.Add_Click($handler)
    $form.Controls.Add($btn)

    # Arrange buttons in two rows
    $xPos += 130
    if ($xPos -gt 400) {
        $xPos = 20
        $yPos += 60
    }
}

$form.ShowDialog()
Clear-Host
Read-Host -Prompt $selection
