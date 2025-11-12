#region | variable declarations and type additions
# add external types
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$current_ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object {$_.InterfaceAlias -notlike "*Loopback" -and $_.IPAddress -notlike "169.*" -and $_.IPAddress -notlike "0.*"} | Select-Object -First 1).IPAddress
$loopback_ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -like "*Loopback*" }).IPAddress

# default user prompted values
$twincat_version = "4024"               # should match version of twincat you want to install.
$server_ip_address = $loopback_ip       # default ahmi server ip address.
$device_ip_address = $current_ip        # default device ip address.
$current_hostname = $env:COMPUTERNAME   # default device name.

# probably should leave these variables alone
$app_install_timeout = [PSCustomObject]@{
    default = 3
    extended = 10
    unreasonable = 30
}
$ahmi_hostname = "hmi.gd.local"
$ahmiv2_dependencies_version = "6.0.31"     # version of .net, asp.net, windowsdesktopruntime
$selection = $null
$script_path = Split-Path -Parent $PSCommandPath
$hosts_file = "C:\Windows\System32\drivers\etc\hosts"

# this custom object controls the info prompt
$info_prompt = [PSCustomObject]@{
    twincat = @{
        default = $twincat_version
        label = "TwinCAT Version (Required):"
        output = $null
    }
    ahmi_server_ip = @{
        default = $server_ip_address
        label = "aHMI Server IP (Required):"
        output = $null
    }
    device_ip = @{
        default = $device_ip_address
        label = "Device IP Address (Optional):"
        output = $null
    }
    device_hostname = @{
        default = $current_hostname
        label = "Device Hostname (Optional):"
        output = $null
    }
}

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
            install_args = "/quiet /norestart"
        }
        frontend = @{
            find_installer = "ahmioptimatefrontend"
            installed_name = "ahmioptimatefrontend"
            installed_version = "**"
            install_args = "/quiet /norestart"
        }
        servicecontroller = @{
            find_installer = "servicecontroller"
            installed_name = "servicecontroller"
            installed_version = "**"
            install_args = "/quiet /norestart"
        }
    }
    optional = @{
        applicationdesigner = @{
            find_installer = "applicationdesigner"
            installed_name = "applicationdesigner"
            installed_version = "**"
            install_args = "/quiet /norestart"
        }
        librarybrowser = @{
            find_installer = "librarybrowser"
            installed_name = "librarybrowser"
            installed_version = "**"
            install_args = "/quiet /norestart"
        }
        twincat = @{
            find_installer = "tc31-xar"
            installed_name = "tc31-xar"
            installed_version = "*$twincat_version*"
            install_args = "/s /clone_wait /v `"/qr REBOOT=ReallySuppress ALLUSERS=1`""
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
        $path = $PSCommandPath
        Start-Process powershell -Verb RunAs -ArgumentList "-ExecutionPolicy Bypass", "-Command `"[console]::WindowWidth=80; [console]::WindowHeight=30; [console]::BufferWidth=[console]::WindowWidth; powershell -File `'$path`'`""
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

function install-application {param ($pgm_to_install, [switch]$skip_install_check, [switch]$unreasonableTimeout, [switch]$extendedtimeout)
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew() 
    $pgm = $null
    $find_installer = $pgm_to_install.find_installer
    $pgm_name = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {$_.FullName -like "*$find_installer*"}
    $pgm = $pgm_name | Select-Object -ExpandProperty FullName
    if ($null -ne $pgm) {
        $is_installed = $null
        $is_installed = test-installed $pgm_to_install.installed_name $pgm_to_install.installed_version
        if (($null -eq $is_installed) -or ($skip_install_check -eq $true)) {
            if ($unreasonableTimeout) { $timeout_in_minutes = $app_install_timeout.unreasonable }
            elseif ($extendedtimeout) { $timeout_in_minutes = $app_install_timeout.extended }
            else {  $timeout_in_minutes = $app_install_timeout.default }
            $timeout = $timeout_in_minutes * 60
            $process = Start-Process $pgm -ArgumentList $pgm_to_install.install_args -PassThru
            $Host.PrivateData.ProgressForegroundColor = [ConsoleColor]::White
            $Host.PrivateData.ProgressBackgroundColor = [ConsoleColor]::DarkGray
            while (-not $process.HasExited -and $stopwatch.Elapsed.TotalSeconds -lt $timeout) {
                $duration = [Math]::Round($stopwatch.ElapsedMilliseconds) / 1000
                $minutes_elapsed = [Math]::Round($duration / 60)
                $seconds_elapsed = [Math]::Round($duration % 60)
                if ($minutes_elapsed -eq 0) { $elapsed = "$seconds_elapsed seconds"}
                else { $elapsed = "$minutes_elapsed minutes and $seconds_elapsed seconds"}
                $progress = @{
                    Activity        = "Installing $pgm_name. This could take up to $timeout_in_minutes minutes."
                    Status          = "Time Elapsed: $elapsed"
                    PercentComplete = ($duration / $timeout) * 100
                }
                Write-Progress @progress
                Start-Sleep -Milliseconds 1000
            }
            if ($process.HasExited) {
                $is_installed = test-installed $pgm_to_install.installed_name $pgm_to_install.installed_version
                if ($null -eq $is_installed) { Write-Warning "$pgm_name failed to install." }
                else {
                    $total_seconds = [Math]::Round($stopwatch.elapsed.totalseconds)
                    $formatted_time = "$([Math]::Round($total_seconds / 60)) Minutes and $([Math]::Round($total_seconds % 60)) Seconds"
                    $end_time = (Get-Date).ToString('HH:mm:ss')
                    Write-Host "$pgm_name finished installing at $end_time in $formatted_time."
                }
            } else {
                Write-Warning "$pgm_name may have failed to install. Timeout of $timeout_in_minutes minutes reached."
                $process.Kill()
            }
        } else {
            Write-Warning "$pgm_name is already installed. Skipping..."
        }
    }
    $stopwatch.stop()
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

function add-file-content { param($new_info, $file)
    $contents = Get-Content $file
    if (-not ($contents -match $new_info)) {
        Add-Content -Path $file -Value $new_info
        Write-Host "Configured Windows Hosts File"
    }
}

function get-info { param([switch]$twincat, [switch]$server_ip, [switch] $device_ip, [switch]$hostname)
    if (($twincat -eq $false) -and ($server_ip -eq $false) -and ($device_ip -eq $false) -and ($hostname -eq $false)) { return $null }
    $prompt_array = @($info_prompt.twincat.default, $info_prompt.ahmi_server_ip.default, $info_prompt.device_ip.default, $info_prompt.device_hostname.default)
    $prompt_labels = @($info_prompt.twincat.label, $info_prompt.ahmi_server_ip.label, $info_prompt.device_ip.label, $info_prompt.device_hostname.label)
    $text_ref = $prompt_labels | ForEach-Object { ($_ -replace "\s*\(.*\):", "") -replace "\s+", "_" }

    $text_enabled = @($twincat, $server_ip, $device_ip, $hostname)
    $infoForm = New-Object System.Windows.Forms.Form
    $infoForm.Text = "Please verify the information shown:"
    $infoForm.Size = New-Object System.Drawing.Size(480,320)
    $infoForm.StartPosition = "CenterScreen"
    $infoForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $infoForm.MaximizeBox = $false
    $infoForm.MinimizeBox = $false

    $y_coord = 20
    $btn_height = 30
    for ($i = 0; $i -lt $prompt_labels.Count; $i++) {
        $label = New-Object System.Windows.Forms.Label
        $label.Text = $prompt_labels[$i]
        $label.Font = New-Object System.Drawing.Font("Consolas",10,[System.Drawing.FontStyle]::Bold)
        $label.Location = New-Object System.Drawing.Point(20,$y_coord)
        $label.Size = New-Object System.Drawing.Size(240,20)
        $infoForm.Controls.Add($label)
        $text = New-Object System.Windows.Forms.TextBox
        $text.Enabled = $text_enabled[$i]
        $text.Location = New-Object System.Drawing.Point(($label.Location.X + $label.Size.Width + 20),$y_coord)
        $text.Font = New-Object System.Drawing.Font("Consolas",10)
        $text.Size = New-Object System.Drawing.Size(($infoForm.ClientSize.Width - $text.Location.X - 20),20)
        if ($text.Enabled) { $text.Text = $prompt_array[$i] }
        $text.Name = $text_ref[$i]
        $infoForm.Controls.Add($text)
        $y_coord += (($infoForm.ClientSize.Height - ($btn_height + 40) -20) / 4)
    }

    $ok_btn = New-Object System.Windows.Forms.Button
    $ok_btn.Text = "Confirm"
    $ok_btn.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
    $ok_btn.Size = New-Object System.Drawing.Size(150,$btn_height)
    $ok_btn.Location = New-Object System.Drawing.Point(($infoForm.ClientSize.Width - $ok_btn.Size.Width - 20),($infoForm.ClientSize.Height - $ok_btn.Size.Height - 20))
    $ok_btn.Name = "ok_btn"
    $ok_btn.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $infoForm.Controls.Add($ok_btn)

    $cancel_btn = New-Object System.Windows.Forms.Button
    $cancel_btn.Text = "Cancel"
    $cancel_btn.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
    $cancel_btn.Size = New-Object System.Drawing.Size(120,$btn_height)
    $cancel_btn.Location = New-Object System.Drawing.Point(20,($infoForm.ClientSize.Height - $cancel_btn.Size.Height - 20))
    $cancel_btn.Name = "cancel_btn"
    $cancel_btn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $infoForm.Controls.Add($cancel_btn)

    $infoForm_result = $infoForm.ShowDialog()
    if ($infoForm_result -eq [System.Windows.Forms.DialogResult]::OK) {
        if (($null -ne $infoForm.Controls["$($text_ref[0])"].Text) -and $twincat) { $info_prompt.twincat.output = $infoForm.Controls["$($text_ref[0])"].Text }
        else { $info_prompt.twincat.output = $info_prompt.twincat.default }
        if (($null -ne $infoForm.Controls["$($text_ref[1])"].Text) -and $server_ip) { $info_prompt.ahmi_server_ip.output = $infoForm.Controls["$($text_ref[1])"].Text }
        else { $info_prompt.ahmi_server_ip.output = $info_prompt.ahmi_server_ip.default }
        if (($null -ne $infoForm.Controls["$($text_ref[2])"].Text) -and $device_ip) { $info_prompt.device_ip.output = $infoForm.Controls["$($text_ref[2])"].Text }
        else { $info_prompt.device_ip.output = $info_prompt.device_ip.default }
        if (($null -ne $infoForm.Controls["$($text_ref[3])"].Text) -and $hostname) { $info_prompt.device_hostname.output = $infoForm.Controls["$($text_ref[3])"].Text }
        else { $info_prompt.device_hostname.output = $info_prompt.device_hostname.default }
        Write-Host "$($info_prompt.twincat.output) - $($info_prompt.ahmi_server_ip.output) - $($info_prompt.device_ip.output) - $($info_prompt.device_hostname.output)"
    }
    else { Exit }
}

<#DEBUGGING
$prompt_labels = @("TwinCAT Version (Required):", "aHMI Server IP (Required):", "Device IP Address (Optional):", "Device Hostname (Optional):")
$text_ref = $prompt_labels | ForEach-Object { ($_ -replace "\s*\(.*\):", "") -replace "\s+", "_" }
$twincat_version = "4024"           # should match version of twincat you want to install.
$server_ip_address = $loopback_ip   # default ahmi server ip address.
$device_ip_address = $current_ip    # default device ip address.
$current_hostname = $env:COMPUTERNAME       # default device name.
DEBUGGING#>

#endregion | functions


# check if admin. if not, restart as admin.
restart-as-admin

# configure powershell window
[Console]::BackgroundColor = 'Black'
[Console]::ForegroundColor = 'White'
[Console]::Title = "aHMI Automated Setup (Administrator)"
Clear-Host

# create a form for a popup
$installMethodForm = New-Object System.Windows.Forms.Form
$installMethodForm.Text = "Select an installation method:"
$installMethodForm.Size = New-Object System.Drawing.Size(550,200)
$installMethodForm.StartPosition = "CenterScreen"
$installMethodForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$installMethodForm.MaximizeBox = $false
$installMethodForm.MinimizeBox = $false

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
    $num_btns_per_row = [Math]::Round(($options.Length - 1) / 2)
    $btn.Size = New-Object System.Drawing.Size([Math]::Round(($installMethodForm.ClientSize.Width - (($num_btns_per_row * 20) + 20)) / $num_btns_per_row),50)
    $btn.Location = New-Object System.Drawing.Point($xPos,$yPos)
    $btn.Name = $btn_ref[$i]

    # tie number to confirmation dialog to yes button (pain)
    $handler = [scriptblock]::Create(@"
        `$result = [System.Windows.Forms.MessageBox]::Show(
            'You have selected $($options[$i]), is this correct?',
            'Selection Confirmation',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if (`$result -eq [System.Windows.Forms.DialogResult]::Yes) {
            `$script:selection = '$i'
            `$installMethodForm.Close()
        }
"@)

    $btn.Add_Click($handler)
    $installMethodForm.Controls.Add($btn)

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
    $installMethodForm.Controls["$($btn_ref[3])"].Enabled = $false    # update ahmi button
}

$installMethodForm.ShowDialog() | Out-Null

get-info -twincat -device_ip -server_ip -hostname

# installing additional stuff depending on the user selection
switch ($selection) {
    1 { [Console]::Title = "aHMI Automated Setup - $($options[1]) (Administrator)"

        install-default
        install-application $apps.optional.applicationdesigner
        install-application $apps.optional.librarybrowser
        install-application $apps.optional.twincat -unreasonableTimeout
        add-file-content  "$server_ip_address    $ahmi_hostname" $hosts_file
    }

    2 { [Console]::Title = "aHMI Automated Setup - $($options[2]) (Administrator)"
        install-default
        add-file-content  "$server_ip_address    $ahmi_hostname" $hosts_file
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
        add-file-content  "$server_ip_address    $ahmi_hostname" $hosts_file
    }

    5 { [Console]::Title = "aHMI Automated Setup - $($options[5]) (Administrator)"
        install-default
        install-application $apps.optional.applicationdesigner
        install-application $apps.optional.notepadpp
        install-application $apps.optional.ultravnc
        install-application $apps.optional.twincat -unreasonableTimeout
        add-file-content  "$server_ip_address    $ahmi_hostname" $hosts_file
    }

    6 { [Console]::Title = "aHMI Automated Setup - $($options[6]) (Administrator)"
        install-default
        install-application $apps.optional.notepadpp
        install-application $apps.optional.ultravnc
        install-application $apps.optional.twincat -unreasonableTimeout
        add-file-content  "$server_ip_address    $ahmi_hostname" $hosts_file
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