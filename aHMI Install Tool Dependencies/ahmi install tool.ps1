#region | variable declarations and type additions
# add external types
Add-Type -AssemblyName System.Windows.Forms

# probably should change these variables
$twincat_version = "4024"                   # should match version of twincat you want to install.
$server_ip_address = "192.168.1.105"        # ahmi server ip address. if left blank default will be used.
$device_ip_address = "192.168.1.105"        # ip address of device being configured. if same as server leave empty.

# probably should leave these variables alone
$app_install_default_timeout = 3            # time in minutes
$app_install_extended_timeout = 10          # time in minutes
$ahmiv2_dependencies_version = "6.0.31"
$selection = $null
$script_path = Split-Path -Parent $PSCommandPath
$default_ip = "127.0.0.1"
$default_hostname = "hmi.gd.local"
$hosts_file = "C:\Windows\System32\drivers\etc\hosts"

# this is the object used to find applications. if you have to change them make sure it matches exactly.
$apps = [PSCustomObject]@{
    dependencies = @{
        dotnet_runtime = @{
            find_installer = "dotnet-runtime"
            installed_name = ".net runtime"
            installed_version = "*$ahmiv2_dependencies_version*"
            install_args = "/install /quiet /norestart"
        }
        aspnet_core = @{
            find_installer = "aspnetcore-runtime"
            installed_name = "asp.net core"
            installed_version = "*$ahmiv2_dependencies_version*"
            install_args = "/install /quiet /norestart"
        }
        windows_desktop_runtime = @{
            find_installer = "windowsdesktop-runtime"
            installed_name = "windows desktop runtime"
            installed_version = "*$ahmiv2_dependencies_version*"
            install_args = "/install /quiet /norestart"
        }
        msedge_webview2 = @{
            find_installer = "microsoftedgewebview2runtime"
            installed_name = "webview2"
            installed_version = "**"
            install_args = "/silent /install"
        }
    }
    ahmi = @{
        backend = @{
            find_installer = "ahmibackend"
            installed_name = "ahmiv2backend"
            installed_version = "**"
            install_args = "/passive /norestart"
        }
        frontend = @{
            find_installer = "ahmioptimatefrontend"
            installed_name = "ahmioptimatefrontend"
            installed_version = "**"
            install_args = "/passive /norestart"
        }
        servicecontroller = @{
            find_installer = "servicecontroller"
            installed_name = "servicecontroller"
            installed_version = "**"
            install_args = "/passive /norestart"
        }
    }
    optional = @{
        applicationdesigner = @{
            find_installer = "applicationdesigner"
            installed_name = "applicationdesigner"
            installed_version = "**"
            install_args = "/passive /norestart"
        }
        librarybrowser = @{
            find_installer = "librarybrowser"
            installed_name = "librarybrowser"
            installed_version = "**"
            install_args = "/passive /norestart"
        }
        twincat = @{
            find_installer = "tc31-full"
            installed_name = "tc31-full"
            installed_version = "*$twincat_version*"
            install_args = "/s /v `"/qr REBOOT=ReallySuppress ALLUSERS=1`""
        }
        notepadpp = @{
            find_installer = "npp"
            installed_name = "notepad++"
            installed_version = "**"
            install_args = "/S /NCRC /noUpdater"
        }
        ultravnc = @{
            find_installer = "ultravnc"
            installed_name = "ultravnc"
            installed_version = "**"
            install_args = "SERVERVIEWER=1 SERVICE=1 PASSWORD=`"jones`" /quiet"
        }
    }
}

#endregion | variable declarations and type additions

#region | functions
function restart-as-admin { param([switch]$force)
    if ($force -or -not ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
        Start-Process powershell "-ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
        exit
    }
}

function test-installed {param($name, $version)
    $64bit = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    $32bit = "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    $user = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    $paths = @($64bit,$32bit,$user) | Where-Object { Test-Path $_ }
    $result = Get-ChildItem $paths | Get-ItemProperty |
    Where-Object { $_.DisplayVersion -like "*$version*" } |
    Where-Object { $_.DisplayName -like "*$name*" } |
    Select-Object DisplayName, DisplayVersion, Publisher, InstallDate
    return $result
}

function monitor-progress{ param($InstallerPath,$PipeName = "DotNetInstallSection")
    $mmf = [System.IO.MemoryMappedFiles.MemoryMappedFile]::CreateOrOpen($PipeName, 1024)
    $accessor = $mmf.CreateViewAccessor()
    $process = Start-Process -FilePath $InstallerPath -ArgumentList "/quiet /norestart /pipe $PipeName" -PassThru

    do {
        Start-Sleep -Seconds 2
        $downloadProgress = $accessor.ReadByte(0)   # m_downloadSoFar
        $installProgress  = $accessor.ReadByte(1)   # m_installSoFar
        Write-Host "Download: $([math]::Round(($downloadProgress/255)*100))% | Install: $([math]::Round(($installProgress/255)*100))%"
    } while (-not $process.HasExited)
}

function Show-ProgressBar { param($percent)
    $width = [Console]::WindowWidth - 10
    if ($width -lt 10) { $width = 10 }
    $filled = [math]::Round(($percent / 100) * $width)
    $empty = $width - $filled

    $bar = "[" + ("#" * $filled) + ("." * $empty) + "]"
    $percentText = "{0,3}%" -f $percent

    # Move cursor to start of line and overwrite
    Write-Host "`r$bar $percentText" -NoNewline
}

function install-application {param ($pgm_to_install, [switch]$skip_install_check, [switch]$longasstimeout, [switch]$extendedtimeout)
    <# DEBUGGING #> $stopwatch = [system.diagnostics.stopwatch]::startnew() 
    $pgm = $null
    $find_installer = $pgm_to_install.find_installer
    $pgm_name = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {$_.FullName -like "*$find_installer*"}
    $pgm = $pgm_name | Select-Object -ExpandProperty FullName
    if ($null -ne $pgm) {
        $is_installed = $null
        $is_installed = test-installed $pgm_to_install.installed_name $pgm_to_install.installed_version
        if (($null -eq $is_installed) -or ($skip_install_check -eq $true)) {
            if ($longasstimeout) { $timeout_in_minutes = 30 }       # 30 minute long ass timeout
            elseif ($extendedtimeout) { $timeout_in_minutes = 10 }  # 10 minute extended timeout
            else {  $timeout_in_minutes = 3 }                       # 3 minute default timeout
            $timeout = $timeout_in_minutes * 60                     # convert minutes to seconds
            Write-Host "Installing $pgm_name. Please Wait up to $timeout_in_minutes minutes..."
            $process = Start-Process $pgm -ArgumentList $pgm_to_install.install_args -PassThru
            while (-not $process.HasExited -and $stopwatch.Elapsed.TotalSeconds -lt $timeout) {
                $width = [console]::WindowWidth - 2
                $size = 5
                if ($width -lt $size) {$width = $size + 2}
                $start = [Math]::Floor($stopwatch.ElapsedMilliseconds / 100) % ($width - $size)
                $bar = '['+('.'*$start)+('#'*$size)+('.'*($width-$size-$start))+']'
                Write-Host "`r$bar" -NoNewline
                Start-Sleep -Milliseconds 100
            }
            if ($process.HasExited) {
                $is_installed = test-installed $pgm_to_install.installed_name $pgm_to_install.installed_version
                if ($null -eq $is_installed) { Write-Warning "$pgm_name failed to install." }
                else {  Write-Host "`n$pgm_name installed successfully." }
            } else {
                Write-Warning "`n$pgm_name may have failed to install."
                $process.Kill()
            }
        } else {
            Write-Warning "$pgm_name is already installed. Skipping..."
        }
    }
    <# DEBUGGING #> $stopwatch.stop()
    <# DEBUGGING #> $total_seconds = [Math]::Round($stopwatch.elapsed.totalseconds)
    <# DEBUGGING #> Write-Host "$pgm_name finished installing at {TIME} in $total_seconds seconds."
}

function set-firewall-rule {
    if (-not (Get-NetFirewallRule -DisplayName "aHMIv2 Backend" -ErrorAction SilentlyContinue)) {
        New-NetFirewallRule -DisplayName "aHMIv2 Backend" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8060 -Profile Private,Public | Out-Null
        Write-Host "Created Firewall Rule for aHMIv2 Backend."
    }
}

function install-default {
    install-application $apps.dependencies.dotnet_runtime -extendedtimeout
    install-application $apps.dependencies.aspnet_core
    install-application $apps.dependencies.windows_desktop_runtime
    install-application $apps.dependencies.msedge_webview2

    install-application $apps.ahmi.backend
    install-application $apps.ahmi.frontend
    install-application $apps.ahmi.servicecontroller

    set-firewall-rule
}

function append-file-content { param($new_info, $file)
    $contents = Get-Content $file
    if (-not ($contents -match $new_info)) {
        Add-Content -Path $file -Value $new_info
        Write-Host "Configured Windows Hosts File"
    }
}

#endregion | functions


# check if admin. if not, restart as admin.
restart-as-admin

# configure powershell window
[Console]::BackgroundColor = 'Black'
[Console]::ForegroundColor = 'White'
[Console]::Title = "aHMI Automated Setup (Administrator)"
Clear-Host

# create a form for a popup
$form = New-Object System.Windows.Forms.Form
$form.Text = "Select an installation method:"
$form.Size = New-Object System.Drawing.Size(546,200)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$form.MaximizeBox = $false
$form.MinimizeBox = $false

# installation options
$options = @("","aHMI for Development","aHMI for Viewing","Update aHMI","aHMI Server on Machine PLC","aHMI Server on Dedicated HMI","aHMI Client")
$btn_ref = $options | ForEach-Object { $_ -replace '\s','' }
$xPos = 20
$yPos = 20

# create buttons with confirmation popup on click
for ($i = 1; $i -lt $options.Count; $i++) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $options[$i]
    $btn.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
    $btn.Size = New-Object System.Drawing.Size(150,50)
    $btn.Location = New-Object System.Drawing.Point($xPos,$yPos)
    $btn.name = $btn_ref[$i]

    # tie number to confirmation dialog yes button (pain)
    $handler = [scriptblock]::Create(@"
        `$result = [System.Windows.Forms.MessageBox]::Show(
            'You have selected $($options[$i]), is this correct?',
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
    $xPos += 170
    if ($xPos -gt 400) {
        $xPos = 20
        $yPos += 70
    }
}

# checking for frontend or backend can take some time depending on the pc and number of apps installed
Write-Output "Please wait a moment..."
$backend_installed = test-installed $apps.ahmi.backend.installed_name $apps.ahmi.backend.installed_version
$frontend_installed = test-installed $apps.ahmi.frontend.installed_name $apps.ahmi.frontend.installed_version

# disable update button if ahmi frontend or backend is not installed
if (-not ([bool]$backend_installed -or [bool]$frontend_installed)) {
    $form.Controls["$($btn_ref[3])"].Enabled = $false    # update ahmi button
}

$form.ShowDialog()
Clear-Host

# check user defined variables
if ($null -eq $server_ip_address) { $server_ip_address = $default_ip }
if ($null -eq $device_ip_address) { $device_ip_address = $server_ip_address }
if ($null -eq $server_ip_address) {
    Write-Warning "TwinCAT Version Not Defined. Please Fix Inside Script."
    pause
    exit
}

# installing additional stuff depending on the user selection
switch ($selection) {
    1 { [Console]::Title = "aHMI Automated Setup - $($options[1]) (Administrator)"
        install-default
        install-application $apps.optional.applicationdesigner
        install-application $apps.optional.librarybrowser
        install-application $apps.optional.twincat -longasstimeout
        append-file-content  "$default_ip    $default_hostname" $hosts_file
    }

    2 { [Console]::Title = "aHMI Automated Setup - $($options[2]) (Administrator)"
        install-default
        append-file-content  "$default_ip    $default_hostname" $hosts_file
    }

    3 { [Console]::Title = "aHMI Automated Setup - $($options[3]) (Administrator)"
        install-application $apps.ahmi.backend $true
        install-application $apps.ahmi.frontend $true
    }

    4 { [Console]::Title = "aHMI Automated Setup - $($options[4]) (Administrator)"
        install-default
        install-application $apps.optional.applicationdesigner
        install-application $apps.optional.librarybrowser
        install-application $apps.optional.notepadpp
        install-application $apps.optional.ultravnc
        append-file-content  "$server_ip_address    $default_hostname" $hosts_file
    }

    5 { [Console]::Title = "aHMI Automated Setup - $($options[5]) (Administrator)"
        install-default
        install-application $apps.optional.applicationdesigner
        install-application $apps.optional.notepadpp
        install-application $apps.optional.ultravnc
        install-application $apps.optional.twincat -longasstimeout
        append-file-content  "$server_ip_address    $default_hostname" $hosts_file
    }

    6 { [Console]::Title = "aHMI Automated Setup - $($options[6]) (Administrator)"
        install-default
        install-application $apps.optional.notepadpp
        install-application $apps.optional.ultravnc
        install-application $apps.optional.twincat -longasstimeout
        append-file-content  "$server_ip_address    $default_hostname" $hosts_file
    }

    default { 
        $popup = New-Object -ComObject WScript.Shell
        $result = $popup.popup("Ignoring will result in only required items being installed.",0,"Selection Result Invalid",2+48)
        switch ($result) {
            3 { exit }              # abort
            4 { restart-as-admin -force }  # retry
            5 { install-default }   # ignore
            default { exit }        # failsafe
        }
     }
}

Write-Host "End"
pause
exit