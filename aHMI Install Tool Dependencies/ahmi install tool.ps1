# these are the arrays used to find applications. if you have to change them make sure it's published to devops.
$applications = [PSCustomObject]@{
    dependencies = [PSCustomObject]@{
        dotnet_runtime = "dotnet-runtime"
        aspnet_core = "aspnetcore-runtime"
        windows_desktop_runtime = "windowsdesktop-runtime"
        msedge_webview2 = "microsoftedgewebview2runtime"
    }
    ahmi = [PSCustomObject]@{
        backend = "ahmibackend"
        frontend = "ahmioptimatefrontend"
        servicecontroller = "servicecontroller"
    }
    optional = [PSCustomObject]@{
        applicationdesigner = "applicationdesigner"
        librarybrowser = "librarybrowser"
        twincat = "tc31-full"
        notepadpp = "npp"
        ultravnc = "ultravnc"
    }
}

# these are what to look up to verify an application installed correctly.
$installed = [PSCustomObject]@{
    dependencies = [PSCustomObject]@{
        dotnet_runtime = ".net runtime"
        aspnet_core = "asp.net core * shared framework"
        windows_desktop_runtime = "windows desktop runtime"
        msedge_webview2 = "webview2"
    }
    ahmi = [PSCustomObject]@{
        backend = "ahmiv2backend"
        frontend = "ahmioptimatefrontend"
        servicecontroller = "servicecontroller"
    }
    optional = [PSCustomObject]@{
        Name = Value
    }
}

# initialize variables
$selection = $null
$ipaddr = $null

# check if admin. if not, restart as admin.
restart-as-admin

# add external types
Add-Type -AssemblyName System.Windows.Forms

# configure powershell window
[Console]::BackgroundColor = 'Black'
[Console]::ForegroundColor = 'White'
[Console]::WindowTitle = "aHMI Automated Setup (Administrator)"
Clear-Host

# create a form for a popup
$form = New-Object System.Windows.Forms.Form
$form.Text = "Select an installation method:"
$form.Size = New-Object System.Drawing.Size(430,180)
$form.StartPosition = "CenterScreen"

# installation options
$options = @("","aHMI for Development","aHMI for Viewing","Update aHMI","aHMI on PLC","aHMI on HMI","aHMI Client")
$xPos = 20
$yPos = 20

# create buttons with confirmation popup on click
for ($i = 1; $i -lt $options.Count; $i++) {
    $opt = $options[$i]
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $opt
    $btn.Font = New-Object System.Drawing.Font("Calibri",10,[System.Drawing.FontStyle]::Bold)
    $btn.Size = New-Object System.Drawing.Size(120,40)
    $btn.Location = New-Object System.Drawing.Point($xPos,$yPos)

    # tie number to confirmation dialog yes button (pain)
    $handler = [scriptblock]::Create(@"
        `$result = [System.Windows.Forms.MessageBox]::Show(
            'You have selected $opt, is this correct?',
            'Selection Confirmation',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if (`$result -eq [System.Windows.Forms.DialogResult]::Yes) {
            `$script:selection = '$i'
            `$form.Close()
        }
"@)

    $btn.Add_Click($handler)
    $form.Controls.Add($btn)

    # make two neat rows of buttons
    $xPos += 130
    if ($xPos -gt 400) {
        $xPos = 20
        $yPos += 60
    }
}

$form.ShowDialog()
Clear-Host

# installing additional stuff depending on the user selection
switch ($selection) {
    1 { install-default }

    2 { install-default }

    3 { install-default }

    4 { install-default }

    5 { install-default }

    6 { install-default }

    default { 
        $popup = New-Object -ComObject WScript.Shell
        $result = $popup.popup("Skipping will result in only required items being installed.",0,"Selection Result Invalid",2+48)
        switch ($result) {
            3 { exit }              # stop
            4 { restart-as-admin }  # retry
            5 { install-default }   # skip
            default { exit }        # failsafe
        }
     }
}


# functions
function restart-as-admin {
    if (-not ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
        Start-Process powershell "-ExecutionPolicy Bypass -WindowStyle Maximized -File `"$PSCommandPath`"" -Verb RunAs
        exit
    }
}

function appInstall {param ($pgm_to_install, $progInstallPath, $progPath, $progName, $description)
    if ($progInstall.ToUpper() -eq "Y") {
        if (-not (Test-Path $progInstallPath)) {
            Write-Output "Launching $description Installer. Follow the prompts on the installer window until it closes."
            $progFullPath = Get-ChildItem -Path $progPath -Filter $progName -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName
            Start-Process $progFullPath -Wait
        } else {
            Write-Warning -Message "$description is already installed. Continuing..."
        }
    }
}

function install-default {
    
}

function check-installed {param($name_to_check)
    $64bit = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    $32bit = "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
    $user = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    Get-ChildItem $64bit,$32bit,$user |
    Get-ItemProperty |
    Where-Object { $_.DisplayName -like "*$name_to_check*" } |
    Select-Object DisplayName, DisplayVersion, Publisher, InstallDate
}

Pause
exit