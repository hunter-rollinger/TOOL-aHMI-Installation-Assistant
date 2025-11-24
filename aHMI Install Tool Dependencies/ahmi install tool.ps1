#region - setup and configuration
# read in parameters 
param(
    [switch]$app_verbose,
    [switch]$app_debug
)

# set window colors
[Console]::BackgroundColor = 'Black'
[Console]::ForegroundColor = 'White'
Clear-Host

# start script timer
$script_start_time = [DateTime]::Now
Write-Host "Script starting execution at $script_start_time"

# check if app is already running
$app_status = Get-Process | Where-Object {$_.MainWindowTitle -like "*aHMI Automated Setup*"} | Format-Table -Property MainWindowTitle,ProcessName,Id
if ($null -ne $app_status) {
    $global:balloon = New-Object System.Windows.Forms.NotifyIcon
    $path = (Get-Process -id $pid).Path
    $balloon.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($path) 
    $balloon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Warning 
    $balloon.BalloonTipText = 'Another instance of the program is already running.'
    $balloon.BalloonTipTitle = 'aHMI Automated Setup' 
    $balloon.Visible = $true 
    $balloon.ShowBalloonTip(10000)
    Exit
} else { [Console]::Title = "aHMI Automated Setup" }    # set window title if not running

# let user know what mode is enabled
if ($app_verbose -or $app_debug) {
    $VerbosePreference = 2
    Write-Verbose "VERBOSE OUTPUT ENABLED"
} else {
    $VerbosePreference = 0
}
if ($app_debug) {
    $DebugPreference = 2
    Write-Debug "DEBUG OUTPUT ENABLED"
} else {
    $DebugPreference = 0
}

# add modules
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

#endregion - setup and configuration

#region | variable declarations and type additions

# probably should leave these variables alone
$loopback_ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -like "*Loopback*" }).IPAddress
$adapter_to_modify = (Get-NetConnectionProfile).InterfaceAlias # | Where-Object {($_.Name -like "*unidentified*") -and ($_.IPv4Connectivity -like "*local*")} | Select-Object -First 1).InterfaceAlias
$current_ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object {$_.InterfaceAlias -eq $adapter_to_modify} | Select-Object -First 1).IPAddress
$ahmi_hostname = "hmi.gd.local"     # default ahmi hostname
$ahmiv2_dependencies_version = "6.0.31"     # version of .net, asp.net, windowsdesktopruntime
$selection = $null
$script_path = Split-Path -Parent $PSCommandPath    # get just the path without the application
$hosts_file = "C:\Windows\System32\drivers\etc\hosts"
$current_hostname = $env:COMPUTERNAME   # default device name.
$server_ip_address = $loopback_ip       # default ahmi server ip address.
$app_install_timeout = [PSCustomObject]@{
    default = 3
    extended = 10
    notimeout = 60
}

<# THESE CAN BE CHANGED IF YOU WANT TO #>
$twincat_version = "4024"               # should match version of twincat you want to install.
$device_ip_address = $current_ip        # default device ip address.
<# THESE CAN BE CHANGED IF YOU WANT TO #>

#region - output for debugging
Write-Debug "ahmi hostname variable:                        $ahmi_hostname"
Write-Debug "ahmi v2 dependencies expected version:         $ahmiv2_dependencies_version"
Write-Debug "script file location:                          $script_path"
Write-Debug "hosts file location:                           $hosts_file"
Write-Debug "current computer hostname:                     $current_hostname"
Write-Debug "default ahmi server ip address:                $server_ip_address"
Write-Debug "current device network adapter ip address:     $device_ip_address"
Write-Debug "current expected twincat version:              $twincat_version"
#endregion - output for debugging

# this custom object controls the info prompt
$info_prompt = [PSCustomObject]@{
    twincat = @{
        default = $twincat_version
        label = "TwinCAT Version:"
        output = $null
    }
    ahmi_server_ip = @{
        fallback = "127.0.0.1"
        default = $server_ip_address
        label = "aHMI Server IP:"
        output = $null
    }
    device_ip = @{
        old = $device_ip_address
        label = "Device IP Address:"
        new = $null
        adapter = $adapter_to_modify
    }
    device_hostname = @{
        old = $current_hostname
        label = "Device Hostname:"
        new = $null
    }
}

# this is the object used to find applications. if you have to change them make sure it matches exactly.
$apps = [PSCustomObject]@{
    dependencies = @{
        dotnet_runtime = @{
            find_installer = 'dotnet-runtime'
            installed_name = '.net runtime'
            installed_version = $ahmiv2_dependencies_version
            install_args = '/install /quiet /norestart'
        }
        aspnet_core = @{
            find_installer = 'aspnetcore-runtime'
            installed_name = 'asp.net core'
            installed_version = $ahmiv2_dependencies_version
            install_args = '/install /quiet /norestart'
        }
        windows_desktop_runtime = @{
            find_installer = 'windowsdesktop-runtime'
            installed_name = 'windows desktop runtime'
            installed_version = $ahmiv2_dependencies_version
            install_args = '/install /quiet /norestart'
        }
        msedge_webview2 = @{
            find_installer = 'microsoftedgewebview2runtime'
            installed_name = 'webview2'
            install_args = '/silent /install'
        }
    }
    ahmi = @{
        backend = @{
            find_installer = 'ahmibackend'
            installed_name = 'ahmiv2backend'
            install_args = '/quiet /norestart'
        }
        frontend = @{
            find_installer = 'ahmioptimatefrontend'
            installed_name = 'ahmioptimatefrontend'
            install_args = '/quiet /norestart'
        }
        servicecontroller = @{
            find_installer = 'servicecontroller'
            installed_name = 'servicecontroller'
            install_args = '/quiet /norestart'
        }
    }
    optional = @{
        applicationdesigner = @{
            find_installer = 'applicationdesigner'
            installed_name = 'applicationdesigner'
            install_args = '/quiet /norestart'
        }
        librarybrowser = @{
            find_installer = 'librarybrowser'
            installed_name = 'librarybrowser'
            install_args = '/quiet /norestart'
        }
        twincat = @{
            find_installer = 'tc31-xar'
            installed_name = 'twincat'
            installed_version = $twincat_version
            install_args = '/s /clone_wait /v"/qr REBOOT=ReallySuppress ALLUSERS=1"'
            cert_name = 'BeckhoffAutomationSecurityCertificate'
            drivers = @('tcesb','tcpnp','tcusb')
            ecat_filename = "ectopology"
            ecat_destination = 'C:\TwinCAT\Io\EcTopology.dll'
            pscmdlets = @('PackageManagement','PowerShellGet','TcXaeMgmt')
        }
        notepadpp = @{
            find_installer = 'npp'
            installed_name = 'notepad++'
            install_args = '/S /NCRC /noUpdater'
        }
        ultravnc = @{
            find_installer = 'ultravnc'
            installed_name = 'ultravnc'
            install_args = 'SERVERVIEWER=1 SERVICE=1 PASSWORD="jones" /quiet'
        }
    }
}

# array of folder names for development tools
$devtools_folder_names = (
    "hmi firmware update tools",
    "optimateiconsmanager",
    "shiftregisterdesigner"
)

#endregion | variable declarations and type additions

#region | isolated functions
function exit-application {
    Pause
    Exit
}
function restart-as-admin { param([switch]$force)
    if ($force -or -not ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
        $path = $PSCommandPath
        if ($app_debug) { Start-Process powershell -Verb RunAs -ArgumentList "-NoExit", "-ExecutionPolicy Bypass", "-WindowStyle Maximized", "-Command `"powershell -File `'$path`'`" -app_debug" }
        elseif ($app_verbose) { Start-Process powershell -Verb RunAs -ArgumentList "-ExecutionPolicy Bypass", "-WindowStyle Maximized", "-Command `"powershell -File `'$path`'`" -app_verbose" }
        else { Start-Process powershell -Verb RunAs -ArgumentList "-ExecutionPolicy Bypass", "-Command `"[console]::WindowWidth=80; [console]::WindowHeight=30; [console]::BufferWidth=[console]::WindowWidth; powershell -File `'$path`'`"" }
        Exit
    }
}
function write-problem { param($output)
    $old_color = [Console]::ForegroundColor
    [Console]::ForegroundColor = 'Red'
    Write-Host "ERROR: $output"
    [Console]::ForegroundColor = $old_color
}
function set-firewall-rule {
    if (-not (Get-NetFirewallRule -DisplayName "aHMIv2 Backend" -ErrorAction SilentlyContinue)) {
        Write-Verbose "$(New-NetFirewallRule -DisplayName "aHMIv2 Backend" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8060 -Profile Private,Public)"
        Write-Host "Created Firewall Rule for aHMIv2 Backend."
        if (-not (Get-NetFirewallRule -DisplayName "aHMIv2 Backend" -ErrorAction SilentlyContinue)) { write-problem "Failed to Create Firewall Rule for aHMI Backend." }
    } else { Write-Host "Firewall Rule Already Exists." }
}
function test-reboot-required {
    if (Get-ChildItem "HKLM:\Software\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending" -ErrorAction Ignore) { return $true }
    if (Get-Item "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired" -ErrorAction Ignore) { return $true }
    if (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" -Name PendingFileRenameOperations -ErrorAction Ignore) { return $true }
    try { 
        $util = [wmiclass]"\\.\root\ccm\clientsdk:CCM_ClientUtilities"
        $status = $util.DetermineIfRebootPending()
        if (($null -ne $status) -and $status.RebootPending) { return $true }
    } catch { }
    return $false
}
function move-devtools {
    $destination_folder = 'C:\aHMI Development Tools'
    if (-not (Test-Path $destination_folder)) { New-Item -Path 'C:\' -Name 'aHMI Development Tools' -ItemType 'Directory' | Out-Null}
    Write-Host "Development Tools destination folder located at $destination_folder."
    foreach ($devtool in $devtools_folder_names) {
        Write-Debug "function move-devtools dev tool name: $devtool"
        $item_name = Get-ChildItem -Recurse | Where-Object {$_.FullName -like "*$devtool*"}
        Write-Debug "function move-devtools source item: $source"
        $source = $item_name | Select-Object -ExpandProperty FullName
        Write-Debug "function move-devtools item name: $item_name"
        $destination = "$destination_folder\$item_name"
        if (Test-Path $destination) { Write-Host "Development Tool: $devtool already in destination folder $destination" }
        else {
            Copy-Item -Path $source -Destination $destination
            $result = Test-Path $destination
            if ($result) { Write-Host "Development Tool: $devtool copied to $destination" }
            else { write-problem "Development Tool: $devtool failed to copy from $source to $destination" }
        }
    }
}
function add-hostname { param($ip_addr, $hostname, $file)
    Write-Debug "function add-hostname:`n   file to be modified: $file`n   new info to be added: $ip_addr`t$hostname"
    $contents = Get-Content $file
    $filter = $contents | Where-Object { (($_ -notmatch "\b$([regex]::Escape($hostname))\b")) -or ($_ -like "*#*")}
    Write-Debug "function add-hostname file contents filtered:`n$filter"
    Set-Content -Path $file -Value $filter
    $contents = Get-Content $file
    Write-Debug "function add-hostname current file contents:`n$contents"
    if (($contents.Length -gt 0) -and ($contents[-1].Trim() -ne '')) { Add-Content -Path $file -Value "`n$ip_addr`t$hostname" -NoNewLine }
    else { Add-Content -Path $file -Value "$ip_addr`t$hostname" -NoNewLine }
    Write-Host "File $file modified successfully."
}
function set-registry { param ( $path, $name, [Int32]$value)
    $path_exists = Test-Path $path
    if (-not $path_exists) {
        Write-Debug "$path_exists did not exist. creating..."
        Write-Verbose "Registry Entry: $(New-Item -Path $path -Force -ErrorAction Continue)"
    }
    if (Test-Path $path) {
        $item_exists = (Get-Item $path).Property -contains $name
        if (-not $item_exists) {
            Write-Debug "$item_exists property did not exist. creating..."
            Write-Verbose "Registry Property: $(New-ItemProperty -Path $path -Name $name -PropertyType DWORD -Value $value -Force -ErrorAction Continue)"
        }
        if ((Get-Item $path).Property -contains $name) {
            $oldValue = (Get-ItemProperty -Path $path -Name $name).$name
            Set-ItemProperty -Path $path -Name $name -Value $value -Force -ErrorAction Continue
            if ((Get-ItemProperty -Path $path -Name $name).$name -eq $value) {
                Write-Host "Registry entry $name located at $path changed from $oldValue to $value"
            } else { write-problem "Failed to change value of $name from $oldValue to $value located at $path." }
        } else { write-problem "Failed to create registry property $name at $path." }
    } else { write-problem "Failed to create registry entry at $path." }
}
#endregion | isolated functions

#region | installation functions
function get-info { param([switch]$twincat, [switch]$server_ip, [switch] $device_ip, [switch]$hostname)
    Write-Debug "start of get-info function:`ntwincat:     $twincat`nserver ip:   $server_ip`ndevice ip:   $device_ip`nhostname:    $hostname"
    if (($twincat -eq $false) -and ($server_ip -eq $false) -and ($device_ip -eq $false) -and ($hostname -eq $false)) { return $null }
    $prompt_array = @($info_prompt.twincat.default, $info_prompt.ahmi_server_ip.default, $info_prompt.device_ip.old, $info_prompt.device_hostname.old)
    $prompt_labels = @($info_prompt.twincat.label, $info_prompt.ahmi_server_ip.label, $info_prompt.device_ip.label, $info_prompt.device_hostname.label)
    $text_ref = $prompt_labels | ForEach-Object { ($_ -replace "\s*\(.*\):", "") -replace "\s+", "_" }

    $text_enabled = @($twincat, $server_ip, $device_ip, $hostname)
    $infoForm = New-Object System.Windows.Forms.Form
    $infoForm.Text = "aHMI Automated Setup - Please verify the information shown:"
    $infoForm.Size = New-Object System.Drawing.Size(480,320)
    $infoForm.StartPosition = "CenterScreen"
    $infoForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $infoForm.MaximizeBox = $false
    $infoForm.MinimizeBox = $false

    $y_coord = 20
    $btn_height = 30
    for ($i = 0; $i -lt $prompt_labels.Count; $i++) {
        $label = New-Object System.Windows.Forms.Label
        $label.Enabled = $text_enabled[$i]
        $label.Text = $prompt_labels[$i]
        $label.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
        $label.Location = New-Object System.Drawing.Point(20,$y_coord)
        $label.Size = New-Object System.Drawing.Size(180,20)
        $infoForm.Controls.Add($label)

        $text = New-Object System.Windows.Forms.TextBox
        $text.Enabled = $text_enabled[$i]
        $text.Location = New-Object System.Drawing.Point(($label.Location.X + $label.Size.Width + 20),$y_coord)
        $text.Font = New-Object System.Drawing.Font("Consolas",12)
        $text.Size = New-Object System.Drawing.Size(($infoForm.ClientSize.Width - $text.Location.X - 20),20)
        if ($text.Enabled) { $text.Text = $prompt_array[$i] }
        $text.Name = $text_ref[$i]
        $infoForm.Controls.Add($text)
        $y_coord += (($infoForm.ClientSize.Height - ($btn_height + 40) -20) / 4)
    }

    # create event handler to trigger confirmation popup
    $click_handler = {
        $confirmation_result = [System.Windows.Forms.MessageBox]::Show(
        'Is all the provided information correct?',
        'Data Input Confirmation',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($confirmation_result -eq [System.Windows.Forms.DialogResult]::Yes) {
            $infoForm.DialogResult = [System.Windows.Forms.DialogResult]::OK
        }
    }

    $ok_btn = New-Object System.Windows.Forms.Button
    $ok_btn.Text = "Confirm"
    $ok_btn.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
    $ok_btn.Size = New-Object System.Drawing.Size(150,$btn_height)
    $ok_btn.Location = New-Object System.Drawing.Point(($infoForm.ClientSize.Width - $ok_btn.Size.Width - 20),($infoForm.ClientSize.Height - $ok_btn.Size.Height - 20))
    $ok_btn.Name = "ok_btn"
    $ok_btn.Add_Click($click_handler)
    $infoForm.Controls.Add($ok_btn)
    $infoForm.AcceptButton = $ok_btn
    Write-Debug "Created accept button on $($infoForm.Text) with name $($ok_btn.Name)"

    $cancel_btn = New-Object System.Windows.Forms.Button
    $cancel_btn.Text = "Cancel"
    $cancel_btn.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
    $cancel_btn.Size = New-Object System.Drawing.Size(120,$btn_height)
    $cancel_btn.Location = New-Object System.Drawing.Point(20,($infoForm.ClientSize.Height - $cancel_btn.Size.Height - 20))
    $cancel_btn.Name = "cancel_btn"
    $cancel_btn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $infoForm.Controls.Add($cancel_btn)
    $infoForm.CancelButton = $cancel_btn
    Write-Debug "Created cancel button on $($infoForm.Text) with name $($cancel_btn.Name)"

    $rx_byte = '(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)'
    $rx_ipv4 = "^($rx_byte\.){3}$rx_byte$"
    $rx_host = '^[A-Za-z][A-Za-z0-9\-]{1,13}[A-Za-z0-9]$'
    $rx_tcat = '^([\d]{4}|[\d]{4}\.[\d]{2})$'

    do {
        $input_valid = $true
        $infoForm_result = $null
        $infoForm_result = $infoForm.ShowDialog()
        Write-Debug "validation status at start of loop: $input_valid"
        if (($infoForm.Controls["$($text_ref[0])"].Text -notmatch $rx_tcat) -and $twincat) {
            Write-Warning "TwinCAT Version is invalid or contains invalid characters. Correct version example:   4024   -OR-   4024.53"; $input_valid = $false
            Write-Debug $infoForm.Controls["$($text_ref[0])"].Text
        }
        Write-Debug "twincat valid result: $input_valid"
        if ((($infoForm.Controls["$($text_ref[1])"].Text -notmatch $rx_ipv4) -and -not [string]::IsNullOrWhiteSpace($infoForm.Controls["$($text_ref[1])"].Text)) -and $server_ip) {
            Write-Warning "aHMI Server IP Address is not valid or contains invalid characters. Correctly formatted example:   192.168.1.50"; $input_valid = $false
            Write-Debug $infoForm.Controls["$($text_ref[1])"].Text
        }
        Write-Debug "server ip valid result: $input_valid"
        if ((($infoForm.Controls["$($text_ref[2])"].Text -notmatch $rx_ipv4) -and -not [string]::IsNullOrWhiteSpace($infoForm.Controls["$($text_ref[2])"].Text)) -and $device_ip) {
            Write-Warning "Device IP Address is not valid or contains invalid characters. Correctly formatted example:   192.168.1.50"; $input_valid = $false
            Write-Debug $infoForm.Controls["$($text_ref[2])"].Text
        }
        Write-Debug "device ip input is null or whitespace: $([string]::IsNullOrWhiteSpace($infoForm.Controls["$($text_ref[2])"].Text))"
        Write-Debug "device ip input valid result: $input_valid"
        if ((($infoForm.Controls["$($text_ref[3])"].Text -notmatch $rx_host) -and -not [string]::IsNullOrWhiteSpace($infoForm.Controls["$($text_ref[3])"].Text)) -and $hostname) {
            Write-Warning "Device Hostname is not valid or contains invalid characters. Please ensure the hostname is between 1 and 15 characters, only contains letters and/or numbers, and that the first character is a letter."; $input_valid = $false
            Write-Debug $infoForm.Controls["$($text_ref[3])"].Text
        }
        Write-Debug "hostname valid result: $input_valid"
        Write-Debug "infoForm_result variable: $infoForm_result"
    } until ($input_valid -or ($infoForm_result -ne [System.Windows.Forms.DialogResult]::OK))
    
    if ($infoForm_result -eq [System.Windows.Forms.DialogResult]::OK) {
        if (($null -ne $infoForm.Controls["$($text_ref[0])"].Text) -and $twincat) { $info_prompt.twincat.output = $infoForm.Controls["$($text_ref[0])"].Text }
        else { $info_prompt.twincat.output = $info_prompt.twincat.default }
        if ($twincat) { Write-Host $($info_prompt.twincat.label) $($info_prompt.twincat.output) }

        if (($null -ne $infoForm.Controls["$($text_ref[1])"].Text) -and $server_ip) { $info_prompt.ahmi_server_ip.output = $infoForm.Controls["$($text_ref[1])"].Text }
        else { $info_prompt.ahmi_server_ip.output = $info_prompt.ahmi_server_ip.default }
        if ($server_ip) { Write-Host $($info_prompt.ahmi_server_ip.label) $($info_prompt.ahmi_server_ip.output) }

        if (($null -ne $infoForm.Controls["$($text_ref[2])"].Text) -and $device_ip) { $info_prompt.device_ip.new = $infoForm.Controls["$($text_ref[2])"].Text }
        else { $info_prompt.device_ip.new = $info_prompt.device_ip.old }
        if ($device_ip) { Write-Host $($info_prompt.device_ip.label) $($info_prompt.device_ip.new) }
        
        if (($null -ne $infoForm.Controls["$($text_ref[3])"].Text) -and $hostname) { $info_prompt.device_hostname.new = $infoForm.Controls["$($text_ref[3])"].Text }
        else { $info_prompt.device_hostname.new = $info_prompt.device_hostname.old }
        if ($hostname) { Write-Host $($info_prompt.device_hostname.label) $($info_prompt.device_hostname.new) }
    }
    else { Write-Debug "infoForm cancel button or x button clicked"; exit-application }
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
    Write-Debug "Function test-installed returned with: `n$($result.DisplayName)   $($result.DisplayVersion)   $($result.Publisher)   $($result.InstallDate)"
    return $result
}
function install-application {param ($pgm_to_install, [switch]$skip_install_check, [switch]$noTimeout, [switch]$extendedtimeout)
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $pgm = $null
    $find_installer = $pgm_to_install.find_installer
    $pgm_name = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {$_.FullName -like "*$find_installer*"}
    Write-Host "Attempting to install $pgm_name. Please wait..."
    $pgm = $pgm_name | Select-Object -ExpandProperty FullName
    Write-Debug "function install-application pgm path: $pgm"
    if ($null -ne $pgm) {
        $is_installed = $null
        $pgm_to_install_name = $pgm_to_install.installed_name
        if ($null -ne $pgm_to_install.installed_version) { $pgm_to_install_version = $pgm_to_install.installed_version } 
        else {$pgm_to_install_version = ""}
        $is_installed = test-installed $pgm_to_install_name $pgm_to_install_version
        if (($null -eq $is_installed) -or ($skip_install_check)) {
            if ($noTimeout) { $timeout_in_minutes = $app_install_timeout.notimeout }
            elseif ($extendedtimeout) { $timeout_in_minutes = $app_install_timeout.extended }
            else { $timeout_in_minutes = $app_install_timeout.default }
            $timeout = $timeout_in_minutes * 60
            Write-Debug "function install-application timeout in seconds: $timeout seconds"
            $process = Start-Process $pgm -ArgumentList $pgm_to_install.install_args -PassThru
            $Host.PrivateData.ProgressForegroundColor = [ConsoleColor]::White
            $Host.PrivateData.ProgressBackgroundColor = [ConsoleColor]::DarkGray
            while (-not $process.HasExited -and ($stopwatch.Elapsed.TotalSeconds -lt $timeout)) {
                $duration = [Math]::Round($stopwatch.ElapsedMilliseconds) / 1000
                $minutes_elapsed = [Math]::Round($duration / 60)
                $seconds_elapsed = [Math]::Round($duration % 60)
                if ($minutes_elapsed -eq 0) { $elapsed = "$seconds_elapsed seconds" }
                else { $elapsed = "$minutes_elapsed minutes and $seconds_elapsed seconds" }
                $progress = @{
                    Activity        = "Installing $pgm_name. This could take up to $timeout_in_minutes minutes."
                    Status          = "Time Elapsed: $elapsed"
                    PercentComplete = ([Math]::Round($stopwatch.ElapsedMilliseconds) / ($timeout * 1000)) * 100
                }
                Write-Progress @progress
                Start-Sleep -Milliseconds 1000
            }
            if ($process.HasExited) {
                $is_installed = test-installed $pgm_to_install_name $pgm_to_install_version
                if ($skip_install_check -or ($null -ne $is_installed)) {
                    $total_seconds = [Math]::Round($stopwatch.elapsed.totalseconds)
                    $formatted_time = "$([Math]::Round($total_seconds / 60)) Minutes and $([Math]::Round($total_seconds % 60)) Seconds"
                    $end_time = (Get-Date).ToString('HH:mm:ss')
                    Write-Host "$pgm_name finished installing at $end_time in $formatted_time."
                }
                else { write-problem "$pgm_name may have failed to install." }
            } else {
                write-problem "$pgm_name may have failed to install. Timeout of $timeout_in_minutes minutes reached."
                $process.Kill()
            }
        } else {
            Write-Warning "$pgm_name is already installed."
        }
    }
    $stopwatch.stop()
}
function install-default {
    Write-Verbose "Applications to be installed: .NET Runtime, ASP.NET Core, Windows Desktop Runtime, Microsoft Edge Web View, aHMI Backend, aHMI Optimate Frontend, aHMI Service Controller"
    
    install-application $apps.dependencies.dotnet_runtime -extendedtimeout
    install-application $apps.dependencies.aspnet_core
    install-application $apps.dependencies.windows_desktop_runtime
    install-application $apps.dependencies.msedge_webview2

    install-application $apps.ahmi.backend
    install-application $apps.ahmi.frontend
    install-application $apps.ahmi.servicecontroller
}
#endregion | installation functions

#region | twincat specific functions
function install-tcprerequisites {
    Write-Host 'Installing TwinCAT Pre-Requisites...'
    if (-not (Get-ChildItem Cert:\LocalMachine\TrustedPublisher | Where-Object {$_.Subject -like "*Beckhoff*"})) {
        $cert = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {$_.FullName -like "*$($apps.optional.twincat.cert_name)*"} | Select-Object -ExpandProperty FullName
        Write-Verbose "$(Import-Certificate -FilePath $cert -CertStoreLocation Cert:\LocalMachine\TrustedPublisher)"
        if (Get-ChildItem Cert:\LocalMachine\TrustedPublisher | Where-Object {$_.Subject -like "*Beckhoff*"}) { Write-Host 'Certificate Installed Successfully.' }
        else { write-problem 'Certificate Failed to Install. A prompt will eventually appear that you will have to click to complete the TwinCAT Runtime installation.' }
    } else { Write-Host "TwinCAT Certificate already installed." }
    foreach ($driver in $apps.optional.twincat.drivers) {
        $tc_driver_status = pnputil /enum-drivers | findstr /I $driver
        if (-not ($tc_driver_status -like "*$driver*")) {
            $driver_path = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {($_.FullName -like "*$driver*") -and ($_.Extension -match '.inf') -and -not ($_.PSIsContainer)} | Select-Object -ExpandProperty FullName
            Write-Verbose "$(pnputil /add-driver $driver_path /install)"
            $install_result = pnputil /enum-drivers | findstr /I $driver
            if ($install_result -like "*$driver*") { Write-Host "Driver $driver Installed Successfully." }
            else{ write-problem "Driver $driver may have failed to install. A prompt will eventually appear that you will have to click to complete the TwinCAT Runtime installation." }
        } else { Write-Host "Driver $driver is already installed." }
    }
}
function edit-tcinstall {
    Write-Host "Modifying TwinCAT Installation. This will only take a moment."
    Write-Debug "function edit-tcinstall executing ethercat topology fix."
    $ethercat_topology_fix = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {$_.FullName -like "*$($apps.optional.twincat.ecat_filename)*"} | Select-Object -ExpandProperty FullName
    Write-Debug "function edit-tcinstall topology fix path: $ethercat_topology_fix"
    Write-Debug "function edit-tcinstall unregistering existing ectopology dll"
    $unreg_existing = Test-Path $apps.optional.twincat.ecat_destination
    Write-Debug "function edit-tcinstall variable value unreg_existing $unreg_existing"
    if ($unreg_existing) {
        $unreg_dll = Start-Process C:\Windows\System32\regsvr32.exe -ArgumentList "/s /u $($apps.optional.twincat.ecat_destination)" -PassThru
        $unreg_dll.WaitForExit(5000)
        $exit_code = $unreg_dll.ExitCode
        Write-Verbose "DLL Unregistration Exit Code: $exit_code"
        if($exit_code -ne 0) {
            Write-Debug "function edit-tcinstall: regsvr32 (uninstall dll) exited with error $exit_code"
        } else { Write-Host "Old EtherCAT Topology DLL Successfully Unregistered" }
    } else { Write-Warning "No existing ECTopology DLL Found. Cannot Unregister." }
    Copy-Item -LiteralPath $ethercat_topology_fix -Destination $apps.optional.twincat.ecat_destination -Force
    $ectopology_moved = Test-Path $apps.optional.twincat.ecat_destination
    Write-Debug "ethercat topology moved? $ectopology_moved"
    if ($ectopology_moved) {
        $register_dll = Start-Process C:\Windows\System32\regsvr32.exe -ArgumentList "/s $($apps.optional.twincat.ecat_destination)" -PassThru
        $register_dll.WaitForExit(5000)
        $exit_code = $register_dll.ExitCode
        Write-Verbose "DLL Registration Exit Code: $exit_code"
        if($exit_code -ne 0) {
            Write-Debug "function edit-tcinstall: regsvr32 (install dll) exited with error $exit_code"
            write-problem "New EtherCAT Topology DLL Failed to Register."
        } else { Write-Host "New EtherCAT Topology DLL Successfully Registered" }
    } else { write-problem "EtherCAT Topology file not found in directory: $($apps.optional.twincat.ecat_destination)" }
}
function set-tcroutes { param( $amsnetid )
    Write-Error "FUNCTION SET-TCROUTES STILL IN DEVELOPMENT"
}
function import-nuget {
    Write-Host 'Importing the NuGet Package Provider...'
    $package_managers_path = 'C:\Program Files\PackageManagement\ProviderAssemblies'
    $min_nuget_version = '2.8.5.208'

    # check if nuget is installed
    $is_nuget_installed = Get-PackageProvider -ListAvailable | Where-Object {($_.Name -like "*nuget*") -and ($_.Version -ge $min_nuget_version)} | Out-Null
    if ($is_nuget_installed.Version -eq [String]::IsNullOrWhiteSpace) { Write-Host 'NuGet already installed and up-to-date enough.'; return $true }

    # check for nuget folder in script dir
    $nuget_folder = Get-ChildItem -Path $script_path -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '')} | Select-Object -ExpandProperty FullName
    if (-not (Test-Path $nuget_folder)) { write-problem 'NuGet folder not found.'; return $false }
    Write-Debug "function import-nuget nuget folder found at $nuget_folder"

    # check for nuget dll inside of nuget folder
    $nuget_dll = Get-ChildItem -Path $nuget_folder -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '.dll')} | Select-Object -ExpandProperty FullName
    if (-not (Test-Path $nuget_dll)) { write-problem 'NuGet folder found but NuGet DLL not found.'; return $false }
    Write-Debug "function import-nuget nuget dll found at $nuget_dll"

    # move nuget folder to package manager location
    Copy-Item -Path $nuget_folder -Destination $package_managers_path -Force -Recurse | Out-Null
    $folder_moved = Get-ChildItem -Path $package_managers_path -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '')} | Select-Object -ExpandProperty FullName
    $dll_moved = Get-ChildItem -Path $package_managers_path -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '.dll')} | Select-Object -ExpandProperty FullName
    if (-not ((Test-Path $folder_moved) -or (Test-Path $dll_moved))) { write-problem 'NuGet folder or DLL not found in Package Provider folder.'; return $false }
    Write-Debug "function import-nuget folder dll successfully moved to $dll_moved"

    # import nuget package provider and check if installed
    $is_nuget_now_installed = Import-PackageProvider -name NuGet -MinimumVersion $min_nuget_version -Force | Out-Null
    if ($is_nuget_now_installed.Version -eq [String]::IsNullOrWhiteSpace) { Write-Host 'NuGet Package Provider failed to import.'; return $false }
    Write-Host 'NuGet Package Provider Successfully Imported.'
    return $true
}
function install-pscmdlets {
    Write-Host "Installing TwinCAT Powershell Modules..."
    $current_repos = Get-PSRepository -WarningAction Ignore | Select-Object -Property Name
    Write-Debug "function install-pscmdlets current repos: $current_repos"
    $repo_path = 'C:\TwinCAT\PSModules'
    $repo_name = 'TwinCAT'
    if (-not ($current_repos -like '*twincat*')) {
        Write-Verbose 'TwinCAT repo not found. Repo will be created.'
        if (-not (Test-Path $repo_path)) { New-Item $repo_path -ItemType Directory -Force | Out-Null; Write-Debug "function install-pscmdlets created directory: $repo_path" }
        Register-PSRepository -Name $repo_name -SourceLocation $repo_path -InstallationPolicy Trusted | Out-Null
        Write-Verbose "Repository $repo_name created with path $repo_path"
    } else { Write-Debug 'function install-pscmdlets repo already exists' }
    $tc_repo = (Get-PSRepository | Where-Object {$_.Name -eq $repo_name}).SourceLocation
    $modules_installed = $true
    foreach ($cmdlet in $apps.optional.twincat.pscmdlets) {
        Write-Host "Installing Powershell Module: $cmdlet"
        $nupkg_name = Get-ChildItem -Path "$script_path" -Recurse | Where-Object {($_.FullName -like "*$cmdlet*") -and ($_.Extension -eq '.nupkg')}
        $nupkg_path = $nupkg_name | Select-Object -ExpandProperty FullName
        Write-Debug "function install-pscmdlets nupkg path: $nupkg_path"
        $destination = "$tc_repo\$nupkg_name"
        Write-Debug "function install-pscmdlets destination path: $destination"
        Copy-Item -Path $nupkg_path -Destination $destination -Force
        if ($cmdlet -like '*tcxae*') { Install-Module $cmdlet -Force -AllowClobber -Scope AllUsers -Repository $repo_name -AcceptLicense }
        else { Install-Module $cmdlet -Force -AllowClobber -Scope AllUsers -Repository $repo_name }
        if ((Get-Module $cmdlet) -eq [String]::IsNullOrWhiteSpace) { write-problem "Powershell Module $cmdlet Failed to Install."; $modules_installed = $false } 
        else { Write-Host "Powershell Module $cmdlet Installed Successfully." }
    }
    return $modules_installed
}
function install-twincat {
    install-tcprerequisites
    Write-Host "Installing TwinCAT..."
    install-application $apps.optional.twincat -noTimeout
    edit-tcinstall
    $nuget_installed = import-nuget
    if ($nuget_installed) { $cmdlets_installed = install-pscmdlets }
    else { write-problem 'NuGet not installed. Cannot install TwinCAT Powershell module without NuGet.' }
    if ($cmdlets_installed) { set-tcroutes }
    else { write-problem 'TwinCAT Powershell module failed to install. TwinCAT Routes not auto-configured.' }
}
#endregion | twincat specific functions


#region | CRITICAL FUNCTIONS
function set-software { param( [switch]$default, [switch]$applicationdesigner, [switch]$librarybrowser, [switch]$notepadpp, [switch]$ultravnc, [switch]$twincat, [switch]$devtools, [switch]$is_server)
    Write-Host 'Beginning software configuration.'

    #region - output for debugging
    Write-Debug "function set-software install default:                 $default"
    Write-Debug "function set-software install application designer:    $applicationdesigner"
    Write-Debug "function set-software install library browser:         $librarybrowser"
    Write-Debug "function set-software install notepad plus plus:       $notepadpp"
    Write-Debug "function set-software install ultra vnc:               $ultravnc"
    Write-Debug "function set-software install twincat:                 $twincat"
    Write-Debug "function set-software move ahmi developer tools:       $devtools"
    #endregion - output for debugging
    
    if ($default) { install-default }
    
    set-firewall-rule       # this should be done by the backend installer now but it lives on here just in case

    # if server ip is null (not needed or not input) use device ip for ahmi server in hosts file. else use loopback fallback ip (127.0.0.1)
    Write-Debug "prompt server ip output: $($info_prompt.ahmi_server_ip.output)`nprompt device ip output: $($info_prompt.device_ip.new)"
    if (($null -ne $info_prompt.ahmi_server_ip.output) -and -not $is_server) { add-hostname $info_prompt.ahmi_server_ip.output $ahmi_hostname $hosts_file }
    elseif (($null -ne $info_prompt.device_ip.new) -and $is_server) { add-hostname $info_prompt.device_ip.new $ahmi_hostname $hosts_file }
    else { add-hostname $info_prompt.ahmi_server_ip.fallback $ahmi_hostname $hosts_file; Write-Verbose "Added Hostname: $ahmi_hostname. Fallback IP Used: $($info_prompt.ahmi_server_ip.fallback)" }

    if ($applicationdesigner) { install-application $apps.optional.applicationdesigner }
    if ($librarybrowser) { install-application $apps.optional.librarybrowser }
    if ($notepadpp) { install-application $apps.optional.notepadpp }
    if ($ultravnc) { install-application $apps.optional.ultravnc }
    if ($twincat) { install-twincat }
    if ($devtools) { move-devtools }
    Write-Host 'Finished software configuration.'
} 
function set-hardware { param( [switch]$hostname, [switch]$netcfg )
    Write-Host 'Beginning hardware configuration.'
    Write-Debug "function set-hardware netcfg:      $netcfg"
    Write-Debug "function set-hardware hostname:    $hostname"
    # check if hostname was requested, ensure hostname is not empty, and check that hostname has changed
    if ($hostname -and ($info_prompt.device_hostname.new -ne [string]::IsNullOrWhiteSpace) -and ($info_prompt.device_hostname.new -ne $info_prompt.device_hostname.old)) {
        Write-Host "Old Device Name: $($info_prompt.device_hostname.old)"
        Write-Host "New Device Name: $($info_prompt.device_hostname.new)"
        $rename_computer = Rename-Computer -NewName $info_prompt.device_hostname.new -Force -PassThru
        Write-Debug "function set-hardware rename computer exit code: $rename_computer"
        if ($rename_computer.HasSucceeded) {
            Write-Debug "function set-hardware rename computer result: $($rename_computer.HasSucceeded)"
            Write-Host "Computer Successfully Renamed. New Name: $($rename_computer.NewComputerName)"
            Write-Verbose "Function Set-Hardware Success - Old Computer Name: $($rename_computer.OldComputerName)"
        } else {
            write-problem "Rename Computer Function Failed." - -ErrorAction Continue
            Write-Verbose "Function Set-Hardware Failed - Old Computer Name: $($rename_computer.OldComputerName)"
            Write-Verbose "Function Set-Hardware Failed - New Computer Name: $($rename_computer.NewComputerName)"
        }
    }
    if ($netcfg -and ($info_prompt.device_ip.new -ne [string]::IsNullOrWhiteSpace) -and ($info_prompt.device_ip.adapter -ne [string]::IsNullOrWhiteSpace) -and ($info_prompt.device_ip.new -ne $info_prompt.device_ip.old)) {
        Write-Verbose "Begin Network Configuration"
        Write-Debug "function set-hardware network adapter $($info_prompt.device_ip.adapter) ip to be changed from $($info_prompt.device_ip.old) to $($info_prompt.device_ip.new)"
        Remove-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -PrefixOrigin 'Manual' -IncludeAllCompartments -Confirm:$false -ErrorAction Ignore | Out-Null
        New-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -IPAddress $info_prompt.device_ip.new | Out-Null
        Set-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -IPAddress $info_prompt.device_ip.new | Out-Null
        if ((Get-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -AddressFamily IPv4).Address -eq $info_prompt.device_ip.old) {
            Write-Host "Network Adapter Configuration Failed. Please check your network configuration to see that it has not broken."
            Write-Verbose "Network Adapter configuration on $($info_prompt.device_ip.adapter) failed to update IP address from $($info_prompt.device_ip.old) to $($info_prompt.device_ip.new)"
        } else { Write-Host "Network Configured Successfully. IP Address on $($info_prompt.device_ip.adapter) set to $($info_prompt.device_ip.new)" }
    }
    Write-Host 'Finished hardware configuration.'
}
function set-registries { param( [switch]$plc )
    Write-Error "SET-REGISITRIES FUNCTION STILL IN DEVELOPMENT"
}
function set-aHMIPostConfig {
    
}
#endregion | CRITICAL FUNCTIONS


<# BEGIN PROGRAM EXECUTION #>

# check if admin. if not, restart as admin.
restart-as-admin

# set window to administrator
[Console]::Title = "aHMI Automated Setup (Administrator)"

#region - create popup to get installation method
$installMethodForm = New-Object System.Windows.Forms.Form
$installMethodForm.Text = "aHMI Automated Setup - Select an installation method:"
$installMethodForm.Size = New-Object System.Drawing.Size(550,200)
$installMethodForm.StartPosition = "CenterScreen"
$installMethodForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$installMethodForm.MaximizeBox = $false
$installMethodForm.MinimizeBox = $false


$exit_form = New-Object System.Windows.Forms.Button
$exit_form.Size = New-Object System.Drawing.Size(0,0)
$exit_form.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
$installMethodForm.Controls.Add($exit_form)
$installMethodForm.CancelButton = $exit_form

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

    # set up event handler to trigger message box on button click
    $click_handler = [scriptblock]::Create(@"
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

    $btn.Add_Click($click_handler)
    $installMethodForm.Controls.Add($btn)
    Write-Debug "Created button on $($installMethodForm.Text) with name $($btn.Name)"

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
if ($null -ne $backend_installed.DisplayVersion) { Write-Verbose "Current aHMI Backend Version is: $($backend_installed.DisplayName) $($backend_installed.DisplayVersion)" }
if ($null -ne $frontend_installed.DisplayVersion) { Write-Verbose "Current aHMI Optimate Frontend Version is: $($frontend_installed.DisplayName) $($frontend_installed.DisplayVersion)" }

# disable update button if ahmi frontend or backend is not installed
if (($null -eq $backend_installed) -or ($null -eq $frontend_installed)) {
    $installMethodForm.Controls["$($btn_ref[3])"].Enabled = $false    # update ahmi button
    Write-Debug "disabled update ahmi button since ahmi is not installed"
} else {
    $apps.ahmi.backend.installed_version = $backend_installed.DisplayVersion
    $apps.ahmi.frontend.installed_version = $backend_installed.DisplayVersion
}

Write-Verbose "Install Method Form Dialog Result: $($installMethodForm.ShowDialog())"
# if selection is null something went wrong or the user closed without clicking a button
if ($null -eq $selection) { Write-Debug "installMethodForm cancel button or x button clicked"; exit-application }
else { Write-Debug "installMethodForm selection: $selection equating to $($options[$selection])" }
#endregion - create popup to get installation method

# determining applications to install based on user selection
switch ($selection) {   # this switch serves to get info and run set-software and set-hardware with the appropriate flags
    1 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # development
        get-info -twincat -server_ip
        Write-Verbose "Additional software to be installed: Application Designer, Library Browser, TwinCAT"
        set-software -default -applicationdesigner -librarybrowser -twincat -is_server
        set-aHMIPostConfig
    }

    2 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # viewing
        set-software -default
        set-aHMIPostConfig
    }

    3 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # update
        install-application $apps.ahmi.backend -skip_install_check
        install-application $apps.ahmi.frontend -skip_install_check
    }

    4 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # server on plc
        get-info -device_ip
        Write-Verbose "Additional software to be installed: Application Designer, Library Browser, Notepad++, UltraVNC"
        set-software -default -applicationdesigner -librarybrowser -notepadpp -ultravnc -is_server
        set-registries -plc
        set-aHMIPostConfig
    }

    5 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # server on hmi
        get-info -twincat -device_ip -hostname
        Write-Verbose "Additional software to be installed: Application Designer, Notepad++, UltraVNC, TwinCAT"
        set-software -default -applicationdesigner -notepadpp -ultravnc -twincat -is_server
        set-hardware -hostname -netcfg
        set-registries
        set-aHMIPostConfig
    }

    6 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # client
        get-info -twincat -device_ip -server_ip -hostname
        Write-Verbose "Additional software to be installed: Notepad++, UltraVNC, TwinCAT"
        set-software -default -notepadpp -ultravnc -twincat
        set-hardware -hostname -netcfg
        set-registries
        set-aHMIPostConfig
    }

    default { 
        $popup = New-Object -ComObject WScript.Shell
        $result = $popup.popup("Clicking Ignore will result in only required items being installed with no further configuration.",0,"Selection Result Invalid",5+48)
        switch ($result) {
            2 { Write-Debug "installMethodForm popup cancel button clicked"; exit-application }              # cancel
            4 { Write-Debug "installMethodForm popup retry button clicked";  restart-as-admin -force }       # retry
            default { exit-application }        # failsafe
        }
     }
}

#region - script ending
$script_end_time = [DateTime]::Now
$calculated_time = $script_end_time - $script_start_time
$hrs = $calculated_time.Hours
$mins = $calculated_time.Minutes
$secs = $calculated_time.Seconds
$script_time = ""

if ($hrs -eq 1) { $script_time += "$hrs Hour " }
elseif ($hrs -gt 1) { $script_time += "$hrs Hours " }
if ($mins -eq 1) { $script_time += "$mins Minute " }
elseif ($mins -gt 1) { $script_time += "$mins Minutes " }
if ($secs -eq 1) { $script_time += "$secs Second" }
elseif ($secs -gt 1) { $script_time += "$secs Seconds" }

Write-Host "Installation Assistant Finished at $script_end_time taking $script_time to execute."
Pause
exit-application
#endregion - script ending