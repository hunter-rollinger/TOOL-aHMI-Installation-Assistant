#region - setup and configuration
param(
    [switch]$app_verbose,
    [switch]$app_debug
)

#region - set colors
$Host.PrivateData.DebugForegroundColor = 'Cyan'
$Host.PrivateData.VerboseForegroundColor = 'Magenta'
$Host.PrivateData.WarningForegroundColor = 'Yellow'
$Host.PrivateData.ErrorForegroundColor = 'Red'
$Host.PrivateData.ProgressForegroundColor = 'White'
$Host.PrivateData.ProgressBackgroundColor = 'Gray'
$Host.UI.RawUI.BackgroundColor = 'Black'
$Host.UI.RawUI.ForegroundColor = 'White'
Clear-Host
#endregion - set colors

# start script timer
$script_start_time = [DateTime]::Now
Write-Output "Script starting execution at $script_start_time"
Write-Output "Please wait a moment..."

# add modules
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

# check if app is already running
$app_status = Get-Process | Where-Object {$_.MainWindowTitle -like "*aHMI Automated Setup*"}
if ($app_status) {
    $balloon = New-Object System.Windows.Forms.NotifyIcon
    $path = (Get-Process -id $pid).Path
    $balloon.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($path)
    $balloon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Warning
    $balloon.BalloonTipText = 'Another instance of the program is already running.'
    $balloon.BalloonTipTitle = 'aHMI Automated Setup'
    $balloon.Visible = $true
    $balloon.ShowBalloonTip(10000)
    $balloon.Dispose()
    Exit
} else { [Console]::Title = "aHMI Automated Setup (Administrator)" }    # set window title if not running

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
#endregion - setup and configuration

#region | variable declarations
$ahmi_hostname = 'hmi.gd.local'     # default ahmi hostname
$hosts_file = 'C:\Windows\System32\drivers\etc\hosts'   # windows hosts file
$user_desktop = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::Desktop)  # this gets the absolute path of the current user desktop
$global_desktop = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::CommonDesktopDirectory)  # this gets the absolute path of the current user desktop
$user_startup = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"
$global_startup = "$env:ALLUSERSPROFILE\Microsoft\Windows\Start Menu\Programs\Startup"
$script_path = Get-Location     # uses get-location now that ps1 is compiled using psexec     # Split-Path -Parent $PSCommandPath    # get just the path without the application
$temp_files_path = "$env:TMP\aHMI Install Tool"
$dependencies_version = '6.0.31'    # ahmi dependencies version
$current_hostname = $env:COMPUTERNAME   # default device name.
$selection = $null      # null :)

$loopback_ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -like "*Loopback*" }).IPAddress # loopback ip should always be 127.0.0.1 but we find it just in case it's different
$adapter_to_modify = (Get-NetConnectionProfile | Where-Object {($_.Name -like "*unidentified*") -and ($_.IPv4Connectivity -notlike "*internet*")} | Select-Object -First 1).InterfaceAlias    # by default the networks on machines are always unidentified and local only since there is no internet connection
$current_ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object {$_.InterfaceAlias -eq $adapter_to_modify} | Select-Object -First 1).IPAddress   # this gets the current ip from the above network adapter

#region - output for debugging
Write-Debug @"
ahmi hostname variable:                        $ahmi_hostname
script file location:                          $temp_files_path
hosts file location:                           $hosts_file
current computer hostname:                     $current_hostname
default ahmi server ip address:                $loopback_ip
network adapter to modify:                     $adapter_to_modify
current device network adapter ip address:     $current_ip
"@
#endregion - output for debugging

# this is the object used to find applications. if you have to change them make sure it matches exactly.
$apps = [PSCustomObject]@{
    dotnet_runtime = @{
        find_installer = 'dotnet-runtime'
        installed_name = '.net runtime'
        installed_version = $dependencies_version
        install_args = '/install /quiet /norestart'
    }
    aspnet_core = @{
        find_installer = 'aspnetcore-runtime'
        installed_name = 'asp.net core'
        installed_version = $dependencies_version
        install_args = '/install /quiet /norestart'
    }
    windows_desktop_runtime = @{
        find_installer = 'windowsdesktop-runtime'
        installed_name = 'windows desktop runtime'
        installed_version = $dependencies_version
        install_args = '/install /quiet /norestart'
    }
    msedge_webview2 = @{
        find_installer = 'microsoftedgewebview2runtime'
        installed_name = 'webview2'
        install_args = '/silent /install'
    }
    ahmi_backend = @{
        find_installer = 'ahmibackend'
        installed_name = 'ahmiv2backend'
        install_args = '/quiet /norestart'
        exe = 'ahmibackend'
    }
    ahmi_frontend = @{
        find_installer = 'ahmioptimatefrontend'
        installed_name = 'ahmioptimatefrontend'
        install_args = '/quiet /norestart'
        exe = 'ahmi.optimate.exe'
    }
    ahmi_servicecontroller = @{
        find_installer = 'servicecontroller'
        installed_name = 'servicecontroller'
        install_args = '/quiet /norestart'
    }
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
        installed_version = '4024'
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

# this custom object controls the info prompt
$info_prompt = [PSCustomObject]@{
    twincat = @{
        default = $apps.twincat.installed_version
        label = "TwinCAT Version:"
        output = $null
    }
    plc_information = @{
        default_ip = '192.168.1.100'
        ip_label = 'PLC IP Address:'
        ip_output = $null
    }
    ahmi_server_ip = @{
        fallback = "127.0.0.1"
        default = $loopback_ip
        label = "aHMI Server IP:"
        output = $null
    }
    device_ip = @{
        old = $current_ip
        label = "Device IP Address:"
        new = $null
        adapter = $adapter_to_modify
    }
    device_hostname = @{
        old = $current_hostname
        label = "Device Hostname:"
        new = $null
    }
    autologin_info = @{
        username_label = 'Username:'
        old_username = $env:USERNAME
        new_username = ''
        password_label = 'Password:'
        password = ''
    }
}
#endregion | variable declarations and type additions

#region | isolated functions
function exit-application {
    Pause
    Exit
}
function restart-device {
    Write-Output 'This computer will be restarted in 60 seconds.'
    show-loadingbar -timeout 60
    Restart-Computer -Force
}
function restart-as-admin { param([switch]$force)
    if ($force -or -not ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
        $path = $PSCommandPath
        if ($app_debug) { Start-Process powershell -Verb RunAs -ArgumentList "-NoExit", "-ExecutionPolicy Bypass", "-WindowStyle Maximized", "-Command `"powershell -File `'$path`'`" -app_debug" }
        elseif ($app_verbose) { Start-Process powershell -Verb RunAs -ArgumentList "-NoExit", "-ExecutionPolicy Bypass", "-WindowStyle Maximized", "-Command `"powershell -File `'$path`'`" -app_verbose" }
        else { Start-Process powershell -Verb RunAs -ArgumentList "-ExecutionPolicy Bypass", "-Command `"[console]::WindowWidth=80; [console]::WindowHeight=30; [console]::BufferWidth=[console]::WindowWidth; powershell -File `'$path`'`"" }
        Exit
    }
}
function show-loadingbar { param([ScriptBlock]$condition = { $true }, [int]$width = 9, [int]$num_dots = 3, [int]$timeout = 600)
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $position = 0   # start at beginning
    $direction = 1  # 1 = right | -1 = left
    Write-Debug "function show-loadingbar:`n`ttimeout is set at $timeout seconds`n`tcondition is set to $condition"
    while ((& $condition) -and ($stopwatch.ElapsedMilliseconds -lt ($timeout * 1000))) {
        $duration = [Math]::Round($stopwatch.ElapsedMilliseconds) / 1000
        $minutes_elapsed = [Math]::Round($duration / 60)
        $seconds_elapsed = [Math]::Round($duration % 60)
        if ($minutes_elapsed -eq 0) { $elapsed = "$seconds_elapsed seconds" }
        else { $elapsed = "$minutes_elapsed minutes and $seconds_elapsed seconds" }
        $dots = '.' * $num_dots
        $space_before = ' ' * $position
        $space_after = ' ' * ($width - $position - $num_dots)
        $frame = "[${space_before}${dots}${space_after}]"
        Write-Host "`rTime Elapsed: $elapsed | $frame" -NoNewline
        $position += $direction
        if (($position -eq 0) -or ($position -eq ($width - $num_dots))) { $direction *= -1 }
        Start-Sleep -Milliseconds 100
    }
    $stopwatch.stop()
    Write-Host ""
    return [Math]::Round($stopwatch.elapsed.totalseconds)
}
function set-firewall { param([switch]$default, [switch]$timesync)
    if (-not (Get-NetFirewallRule -DisplayName "aHMIv2 Backend" -ErrorAction SilentlyContinue) -and $default) {
        Write-Verbose "$(New-NetFirewallRule -DisplayName "aHMIv2 Backend" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8060 -Profile Any)"
        if (-not (Get-NetFirewallRule -DisplayName "aHMIv2 Backend" -ErrorAction SilentlyContinue)) { Write-Error "Failed to Create Firewall Rule for aHMI Backend." }
        else { Write-Output "Created Firewall Rule for aHMIv2 Backend." }
    } else { Write-Output "aHMI Backend Firewall Rule Already Exists." }
    
    if (-not (Get-NetFirewallRule -DisplayName "Windows Time Service" -ErrorAction SilentlyContinue) -and $timesync) {
        Write-Verbose "$(New-NetFirewallRule -DisplayName "Windows Time Service" -Direction Inbound -Action Allow -Protocol UDP -LocalPort 123 -Profile Any)"
        Write-Verbose "$(New-NetFirewallRule -DisplayName "Windows Time Service" -Direction Outbound -Action Allow -Protocol UDP -LocalPort 123 -Profile Any)"
        if (-not (Get-NetFirewallRule -DisplayName "Windows Time Service" -ErrorAction SilentlyContinue)) { Write-Error "Failed to Create Firewall Rule for Windows Time Service." }
        else { Write-Output "Created Firewall Rule for Windows Time Service." }
    } else { Write-Output "aHMI Backend Firewall Rule Already Exists." }
}
function add-hostname { param($ip_addr, $hostname, $file)
    $content = "$ip_addr`t$hostname"
    Write-Debug "function add-hostname:`n   file to be modified: $file`n   new info to be added: $content"
    $filter = Get-Content $file | Where-Object {($_ -match "^\s*$ip_addr\s+$hostname\s*$")}
    Write-Debug "function add-hostname file contents filtered:`n$filter"
    if ($null -eq $filter) {
        Add-Content -Path $file -Value $content;
        Write-Output "File $file modified successfully."
    } else { Write-Verbose "No modification necessary for file $file" }
}
function set-registry { param ( $path, $name, $value, [switch]$dword, [switch]$string, [switch]$binary)
    $path_exists = Test-Path $path
    if (-not $path_exists) {
        Write-Debug "$path_exists did not exist. creating..."
        Write-Verbose "Registry Entry: $(New-Item -Path $path -Force -ErrorAction Continue)"
    }
    if (Test-Path $path) {
        $item_exists = (Get-Item $path).Property -contains $name
        if (-not $item_exists -and $dword) {
            Write-Debug "$item_exists property did not exist. creating..."
            Write-Verbose "Registry Property: $(New-ItemProperty -Path $path -Name $name -PropertyType DWORD -Value $value -Force -ErrorAction Continue)"
        }
        if (-not $item_exists -and $string) {
            Write-Debug "$item_exists property did not exist. creating..."
            Write-Verbose "Registry Property: $(New-ItemProperty -Path $path -Name $name -PropertyType String -Value $value -Force -ErrorAction Continue)"
        }
        if (-not $item_exists -and $binary) {
            Write-Debug "$item_exists property did not exist. creating..."
            Write-Verbose "Registry Property: $(New-ItemProperty -Path $path -Name $name -PropertyType Binary -Value $value -Force -ErrorAction Continue)"
        }
        if ((Get-Item $path).Property -contains $name) {
            $oldValue = (Get-ItemProperty -Path $path -Name $name).$name
            Set-ItemProperty -Path $path -Name $name -Value $value -Force -ErrorAction Continue
            if ((Get-ItemProperty -Path $path -Name $name).$name -eq $value) {
                Write-Verbose "Registry entry $name located at $path changed from $oldValue to $value"
            } else { Write-Error "Failed to change value of $name from $oldValue to $value located at $path." }
        } else { Write-Error "Failed to create registry property $name at $path." }
    } else { Write-Error "Failed to create registry entry at $path." }
}
function expand-zip {
    $zip_file = "$temp_files_path\Dependencies.zip"
    $extracted = "$temp_files_path\Extracted Files"
    if (Test-Path $extracted) { Remove-Item $extracted -Force -Recurse }
    Expand-Archive -Path $zip_file -DestinationPath $extracted -Force
    if (Test-Path $extracted) { Write-Verbose "ZIP File Extracted to $($temp_files_path)" }
    else { Write-Error 'Required ZIP File Failed to Extract.'; exit-application }
}
function get-duration {
    $current_timestamp = [DateTime]::Now
    $calculated_time = $current_timestamp - $script_start_time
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

    return $script_time
}
function set-shortcut { param($source, $destination, $arguments, $icon)
    $temp_path = "$temp_files_path\shortcut.lnk"
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($temp_path)
    $shortcut.TargetPath = $source
    if (-not [String]::IsNullOrWhiteSpace($arguments)) { $shortcut.Arguments = $arguments }
    if (-not [String]::IsNullOrWhiteSpace($icon) -and -not (Test-Path $icon)) { $shortcut.IconLocation = $icon }
    $shortcut.Save()
    Move-Item -Path $temp_path -Destination $destination -Force
    Write-Output "Shortcut Created at $destination"
}
function set-timesync { param([switch]$is_client)
    $time_server = $info_prompt.ahmi_server_ip.output
    Write-Output "Configuring Windows Time Service."
    $service = 'w32time'
    w32tm.exe /register | Write-Debug
    $status = (Get-Service -Name $service).Status
    if ($status -ne 'Stopped' ) { Stop-Service -Name $service; Write-Debug 'function set-timesync stopped windows time service' }
    if (-not $is_client) {
        set-registry -path 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' -name 'LocalNTP' -value 1 -dword
        set-registry -path 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\NtpServer' -name 'Enabled' -value 1 -dword
        set-registry -path 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Config' -name 'AnnounceFlags' -value 5 -dword
        Write-Output 'Configured Windows Time Service. This device is now a Windows Time Server.'
    } else {
        if (-not [string]::IsNullOrWhiteSpace($time_server)) {
            Remove-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DateTime\Servers' -Recurse -Force -ErrorAction Ignore | Out-Null
            set-registry -path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DateTime\Servers' -name '1' -value $time_server -string
            w32tm.exe /config /manualpeerlist:"$($time_server)" | Out-Null
            Write-Output "Configured Windows Time Service to Synchronize with IP Address: $time_server."
        } else { Write-Error 'Time Server Not Configured. aHMI Server IP is Not Valid.'; Write-Debug 'function set-timesync failed' }
    }
    sc.exe qtriggerinfo w32time delete | Write-Debug
    Set-Service -Name $service -StartupType Automatic
    Start-Service -Name $service
    Write-Output 'Windows Time Service Restarted.'
    if ($is_client) {
        Write-Output "Time Synchronized with Windows Time Server $time_server."
        w32tm.exe /resync
    }
}
function set-autologin { param($old_username, $new_username, $password)
    Rename-LocalUser -Name $old_username -NewName $new_username
    Set-LocalUser -Name $new_username -Password (ConvertTo-SecureString $password -AsPlainText -Force)
    Write-Output "User Login Information Changed:`n`tOld Username:`t$old_username`n`tNew Username:`t$new_username`n`tNew Password:`t$password"
    $registry_path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    set-registry -path $registry_path -name 'AutoAdminLogon' -dword -value 1
    set-registry -path $registry_path -name 'DefaultUserName' -string -value $new_username
    set-registry -path $registry_path -name 'DefaultPassword' -string -value $password
    Write-Output "Device Auto-Login Configured:`n`tUsername:`t$new_username`n`tPassword:`t$password"
}
function set-shortcuts { param([switch]$machine)
    $backend_src = (Get-ChildItem -Path $env:ProgramFiles -Recurse | Where-Object {($_.Attributes -notlike 'Directory') -and ($_.Name -like "*$($apps.ahmi_backend.exe)*") -and ($_.Extension -like '*exe*')} | Select-Object -First 1).FullName
    $icon = (Get-ChildItem -Path $global_desktop -Recurse | Where-Object {($_.Name -like '*gear*') -and ($_.Extension -like '*ico*')} | Select-Object -first 1).FullName
    Write-Debug "function set-shortcuts backend source $backend_src"
    Write-Debug "function set-shortcuts backend shortcut icon $icon"
    set-shortcut -source $backend_src -destination "$global_desktop\ahmi\aHMI Backend.lnk" -icon $icon
    
    if ($machine) {
        $frontend_src = (Get-ChildItem -Path $env:ProgramFiles -Recurse | Where-Object {($_.Attributes -notlike 'Directory') -and ($_.Name -like "*$($apps.ahmi_frontend.exe)*") -and ($_.Extension -like '*exe*')} | Select-Object -First 1).FullName
        Write-Debug "function set-shortcuts backend source $frontend_src"
        set-shortcut -source $frontend_src -destination "$global_startup\aHMI Optimate Frontend.lnk"
        
        $showtaskbar_src = (Get-ChildItem -Path $env:ProgramFiles -Recurse | Where-Object {($_.Attributes -notlike 'Directory') -and ($_.Name -like "*showtaskbar*") -and ($_.Extension -like '*exe*')} | Select-Object -First 1).FullName
        Write-Debug "function set-shortcuts backend source $showtaskbar_src"
        set-shortcut -source $showtaskbar_src -destination "$global_desktop\ahmi\Show Task Bar.lnk" 

        if (Test-Path "$global_desktop\ApplicationDesigner.lnk") { 
            Move-Item -Path "$global_desktop\ApplicationDesigner.lnk" -Destination "$global_desktop\ahmi\Application Designer.lnk"
            Write-Debug "function set-shortcuts item $global_desktop\ApplicationDesigner.lnk moved to $global_desktop\ahmi\Application Designer.lnk"
        }
        if (Test-Path "$global_desktop\LibraryBrowser.lnk") {
            Move-Item -Path "$global_desktop\LibraryBrowser.lnk" -Destination "$global_desktop\ahmi\Library Browser.lnk"
            Write-Debug "function set-shortcuts item $global_desktop\LibraryBrowser.lnk moved to $global_desktop\ahmi\Library Browser.lnk"
        }
        if (Test-Path "$global_desktop\aHMIOptimate.lnk") {
            Rename-Item -Path "$global_desktop\aHMIOptimate.lnk" -NewName "aHMI Optimate.lnk"
            Write-Debug "function set-shortcuts item aHMIOptimate.lnk renamed to aHMI Optimate.lnk"
        }
        $vnc_items = Get-ChildItem -Path $user_desktop | Where-Object {($_.Name -like "*vnc*")} | Select-Object FullName
        if ($null -ne $vnc_items) { foreach ($path in $vnc_items) { Remove-Item -Path $path.FullName -Force; Write-Debug "function set-shortcuts deleted item $($item.FullName)" } }
    }
}
#endregion | isolated functions

#region | installation functions
function get-info { param([switch]$twincat, [switch]$server_ip, [switch] $device_ip, [switch]$hostname, [switch]$plc, [switch]$autologin)
    Write-Debug "start of get-info function:`ntwincat:     $twincat`nserver ip:   $server_ip`ndevice ip:   $device_ip`nhostname:    $hostname`nplc:    $plc"
    if (($twincat -eq $false) -and ($server_ip -eq $false) -and ($device_ip -eq $false) -and ($hostname -eq $false) -and ($plc -eq $false)) { return $null }

    # these 3 arrays must be changed if any item is added or removed from this form
    $prompt_array = @($info_prompt.twincat.default, $info_prompt.plc_information.default_ip, $info_prompt.ahmi_server_ip.default, $info_prompt.device_ip.old, $info_prompt.device_hostname.old, $info_prompt.autologin_info.old_username, '')
    $prompt_labels = @($info_prompt.twincat.label, $info_prompt.plc_information.ip_label, $info_prompt.ahmi_server_ip.label, $info_prompt.device_ip.label, $info_prompt.device_hostname.label, $info_prompt.autologin_info.username_label, $info_prompt.autologin_info.password_label)
    $text_enabled = @($twincat, $plc, $server_ip, $device_ip, $hostname, $autologin, $autologin)

    $infoForm = New-Object System.Windows.Forms.Form
    $infoForm.Text = "aHMI Automated Setup - Please verify the information shown:"
    $infoForm.Size = New-Object System.Drawing.Size(480,320)
    $infoForm.StartPosition = "CenterScreen"
    $infoForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $infoForm.MaximizeBox = $false
    $infoForm.MinimizeBox = $false
    $infoForm.Width = 480
    $btn_height = 30

    # this is the automatically generated array of identifiers for text items
    $text_ref = $prompt_labels | ForEach-Object { ($_ -replace "\s*\(.*\):", "") -replace "\s+", "_" }

    $y_coord = 20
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
        $text.Size = New-Object System.Drawing.Size(($infoForm.ClientSize.Width - $text.Location.X - 10),20)
        if ($text.Enabled) { $text.Text = $prompt_array[$i] }
        $text.Name = $text_ref[$i]
        $infoForm.Controls.Add($text)
        $y_coord += 50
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
    $ok_btn.Location = New-Object System.Drawing.Point(($infoForm.ClientSize.Width - $ok_btn.Size.Width - 10),$y_coord)
    $ok_btn.Name = "ok_btn"
    $ok_btn.Add_Click($click_handler)
    $infoForm.Controls.Add($ok_btn)
    $infoForm.AcceptButton = $ok_btn
    Write-Debug "Created accept button on $($infoForm.Text) with name $($ok_btn.Name)"

    $cancel_btn = New-Object System.Windows.Forms.Button
    $cancel_btn.Text = "Cancel"
    $cancel_btn.Font = New-Object System.Drawing.Font("Consolas",12,[System.Drawing.FontStyle]::Bold)
    $cancel_btn.Size = New-Object System.Drawing.Size(120,$btn_height)
    $cancel_btn.Location = New-Object System.Drawing.Point(20,$y_coord)
    $cancel_btn.Name = "cancel_btn"
    $cancel_btn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $infoForm.Controls.Add($cancel_btn)
    $infoForm.CancelButton = $cancel_btn
    Write-Debug "Created cancel button on $($infoForm.Text) with name $($cancel_btn.Name)"

    $infoForm.Height = ($y_coord + $btn_height + 50)

    $rx_byte = '(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)'
    $rx_ipv4 = "^($rx_byte\.){3}$rx_byte$"
    $rx_host = '^[a-zA-Z0-9]{1,14}$'
    $rx_tcat = '^([\d]{4}|[\d]{4}\.[\d]{2})$'
    $rx_username_invalid = '^[a-zA-Z0-9]{1,20}$'
    $rx_password_invalid = '^[a-zA-Z0-9]$'

    do {
        $input_valid = $true
        $infoForm_result = $null
        $infoForm_result = $infoForm.ShowDialog()

        if (($infoForm.Controls[$($text_ref[0])].Text -notmatch $rx_tcat) -and $twincat) {
            Write-Warning "TwinCAT Version is invalid or contains invalid characters. Correct version example:   4024   -OR-   4024.53"
            $input_valid = $false
            Write-Debug $infoForm.Controls[$($text_ref[0])].Text
        }

        if (($infoForm.Controls["$($text_ref[1])"].Text -notmatch $rx_ipv4) -and $plc) {
            Write-Warning "PLC IP Address is not valid or contains invalid characters. Correctly formatted example:   192.168.1.100"
            $input_valid = $false
            Write-Debug $infoForm.Controls["$($text_ref[1])"].Text
        }

        if (($infoForm.Controls[$($text_ref[2])].Text -notmatch $rx_ipv4) -and $server_ip) {
            Write-Warning "aHMI Server IP Address is not valid or contains invalid characters. Correctly formatted example:   192.168.1.105"
            $input_valid = $false
            Write-Debug $infoForm.Controls["$($text_ref[2])"].Text
        }

        if (($infoForm.Controls[$($text_ref[3])].Text -notmatch $rx_ipv4) -and $device_ip) {
            Write-Warning "Device IP Address is not valid or contains invalid characters. Correctly formatted example:   192.168.1.105"
            $input_valid = $false
            Write-Debug $infoForm.Controls[$($text_ref[3])].Text
        }

        if (($infoForm.Controls[$($text_ref[4])].Text -notmatch $rx_host) -and $hostname) {
            Write-Warning "Device Hostname is not valid or contains invalid characters. Please ensure the hostname is between 1 and 15 characters, only contains letters and/or numbers, and that the first character is a letter."
            $input_valid = $false
            Write-Debug $infoForm.Controls[$($text_ref[4])].Text
        }

        if (($infoForm.Controls[$($text_ref[5])].Text -notmatch $rx_username_invalid) -and $autologin) {
            Write-Warning 'Account Username is Invalid. Username must consist of ONLY alphanumeric characters.'
            $input_valid = $false
            Write-Debug $infoForm.Controls[$($text_ref[5])].Text
        }

        if (($infoForm.Controls[$($text_ref[6])].Text -notmatch $rx_password_invalid) -and $autologin) {
            Write-Warning 'Account Password is Invalid. Password must consist of ONLY alphanumeric characters.'
            $input_valid = $false
            Write-Debug $infoForm.Controls[$($text_ref[6])].Text
        }

        Write-Debug "infoForm_result variable: $infoForm_result"
    } until ($input_valid -or ($infoForm_result -ne [System.Windows.Forms.DialogResult]::OK))

    if ($infoForm_result -eq [System.Windows.Forms.DialogResult]::OK) {
        if (($null -ne $infoForm.Controls["$($text_ref[0])"].Text) -and $twincat) { $info_prompt.twincat.output = $infoForm.Controls["$($text_ref[0])"].Text }
        else { $info_prompt.twincat.output = $info_prompt.twincat.default }
        if ($twincat) { "Write-Output $($info_prompt.twincat.label) $($info_prompt.twincat.output)" }

        if (($null -ne $infoForm.Controls["$($text_ref[1])"].Text) -and $plc) { $info_prompt.plc_information.ip_output = $infoForm.Controls["$($text_ref[1])"].Text }
        else { $info_prompt.plc_information.ip_output = $info_prompt.plc_information.default_ip }
        if ($plc) { "Write-Output $($info_prompt.plc_information.ip_label) $($info_prompt.plc_information.ip_output)" }

        if (($null -ne $infoForm.Controls["$($text_ref[2])"].Text) -and $server_ip) { $info_prompt.ahmi_server_ip.output = $infoForm.Controls["$($text_ref[2])"].Text }
        else { $info_prompt.ahmi_server_ip.output = $info_prompt.ahmi_server_ip.default }
        if ($server_ip) { "Write-Output $($info_prompt.ahmi_server_ip.label) $($info_prompt.ahmi_server_ip.output)" }

        if (($null -ne $infoForm.Controls["$($text_ref[3])"].Text) -and $device_ip) { $info_prompt.device_ip.new = $infoForm.Controls["$($text_ref[3])"].Text }
        else { $info_prompt.device_ip.new = $info_prompt.device_ip.old }
        if ($device_ip) { "Write-Output $($info_prompt.device_ip.label) $($info_prompt.device_ip.new)" }

        if (($null -ne $infoForm.Controls["$($text_ref[4])"].Text) -and $hostname) { $info_prompt.device_hostname.new = $infoForm.Controls["$($text_ref[4])"].Text }
        else { $info_prompt.device_hostname.new = $info_prompt.device_hostname.old }
        if ($hostname) { "Write-Output $($info_prompt.device_hostname.label) $($info_prompt.device_hostname.new)" }

        if (($null -ne $infoForm.Controls["$($text_ref[5])"].Text) -and $autologin) { $info_prompt.autologin_info.new_username = $infoForm.Controls["$($text_ref[5])"].Text }
        else { $info_prompt.autologin_info.new_username = $info_prompt.autologin_info.old_username }
        if ($autologin) { "Write-Output $($info_prompt.autologin_info.username_label) $($info_prompt.autologin_info.new_username)" }

        if (($null -ne $infoForm.Controls["$($text_ref[6])"].Text) -and $autologin) { $info_prompt.autologin_info.password = $infoForm.Controls["$($text_ref[6])"].Text }
        # there is no way to obtain the old password so there is no else statement for the password
        if ($autologin) { Write-Output "$($info_prompt.autologin_info.password_label) $($info_prompt.autologin_info.password)" }
    }
    else { Write-Debug "infoForm cancel button or x button clicked"; exit-application }
}
function test-installed { param($name, $version)
    $64bit = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    $32bit = "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    $user = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"                     # lilo and stitch :)        (look at the line number)       -hunter
    $paths = @($64bit,$32bit,$user) | Where-Object { Test-Path $_ }
    $result = Get-ChildItem $paths | Get-ItemProperty | Where-Object { ($_.DisplayVersion -like "*$version*") -and ($_.DisplayName -like "*$name*") } | Select-Object DisplayName, DisplayVersion, Publisher, InstallDate
    Write-Debug "Function test-installed returned with: `n$($result.DisplayName)`t$($result.DisplayVersion)`t$($result.Publisher)`t$($result.InstallDate)`t$($result.InstallLocation)"
    return $result
}
function install-application { param ($pgm_to_install, [switch]$skip_install_check)
    if ($skip_install_check) { $pgm_search = Get-ChildItem -Path $script_path -Recurse | Where-Object {$_.FullName -like "*$($pgm_to_install.find_installer)*"} }
    if ($null -eq $pgm_name) { $pgm_search = Get-ChildItem -Path $temp_files_path -Recurse | Where-Object {$_.FullName -like "*$($pgm_to_install.find_installer)*"} }
    $pgm_result = $pgm_search | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $pgm_path = $pgm_result.FullName
    $pgm_name = $pgm_result.Name
    Write-Output "Attempting to install $pgm_name. Please wait..."
    Write-Debug "function install-application pgm path: $pgm_path"

    if ($null -ne $pgm_path) {
        $is_installed = $null
        $pgm_to_install_name = $pgm_to_install.installed_name
        if ($null -ne $pgm_to_install.installed_version) { $pgm_to_install_version = $pgm_to_install.installed_version }
        else {$pgm_to_install_version = ""}
        $is_installed = test-installed $pgm_to_install_name $pgm_to_install_version
        if (($null -eq $is_installed) -or ($skip_install_check)) {
            $process = Start-Process $pgm_path -ArgumentList $pgm_to_install.install_args -PassThru
            Write-Output "Installing $pgm_name. This may take a while."
            if ($pgm_path -like $apps.twincat.find_installer) { 
                Write-Debug 'function install-application twincat installer detected. setting loadingbar timeout to 10 minutes.'
                $total_seconds = show-loadingbar -condition { (-not $process.HasExited) } -timeout 3600
            }
            else { $total_seconds = show-loadingbar -condition { (-not $process.HasExited) } }  # default timeout is 10 minutes
            if ($process.HasExited) {
                $is_installed = test-installed $pgm_to_install_name $pgm_to_install_version
                if ($skip_install_check -or ($null -ne $is_installed)) {
                    $formatted_time = "$([Math]::Round($total_seconds / 60)) Minutes and $([Math]::Round($total_seconds % 60)) Seconds"
                    $end_time = (Get-Date).ToString('HH:mm:ss')
                    Write-Output "$pgm_name finished installing at $end_time in $formatted_time."
                }
                else { Write-Error "$pgm_name may have failed to install." }
            } else {
                Write-Error "$pgm_name may have failed to install."
                $process.Kill()
            }
        } else {
            Write-Warning "$pgm_name is already installed."
        }
    }
}
function install-default {
    Write-Verbose "Applications to be installed: .NET Runtime, ASP.NET Core, Windows Desktop Runtime, Microsoft Edge Web View, aHMI Backend, aHMI Optimate Frontend, aHMI Service Controller"

    install-application $apps.dotnet_runtime
    install-application $apps.aspnet_core
    install-application $apps.windows_desktop_runtime
    install-application $apps.msedge_webview2

    install-application $apps.ahmi_backend
    install-application $apps.ahmi_frontend
    install-application $apps.ahmi_servicecontroller
}
function move-devtools {
    $destination_folder = 'C:\aHMI Development Tools'
    if (-not (Test-Path $destination_folder)) { New-Item -Path 'C:\' -Name 'aHMI Development Tools' -ItemType 'Directory' | Out-Null}
    $folder = (Get-ChildItem $temp_files_path -Recurse -Attributes Directory | Where-Object {$_.FullName -match "aHMI Development Tools"}).FullName
    Write-Debug "function move-devtools item name: $item_name"
    Copy-Item -Path $folder -Destination $destination_folder
    Write-Output "Development Tools moved to $destination_folder"
}
function add-scripts { param([switch]$restart, [switch]$timesync, [switch]$autovnc)
    if ($restart -or $timesync -or $autovnc) {
        $destination = "$global_desktop\ahmi"
        if (-not (Test-Path $destination)) { New-Item -Path $destination -Name 'Scripts' -ItemType 'Directory' -Force | Out-Null}
        $scripts_folder = (Get-ChildItem -Path $temp_files_path -Attributes Directory -Recurse | Where-Object {$_.FullName -match "Scripts"}).FullName
        Copy-Item -Path $scripts_folder -Destination $destination -Recurse -Force
        $vnc_path = "%programfiles%\uvnc bvba\UltraVNC\vncviewer.exe"
        $vnc_args = "-connect $($info_prompt.ahmi_server_ip.output) -password jones -autoreconnect 3 -disablesponsor -keepalive 31536000 -restricted -nostatus -notoolbar -fullscreen -shared -nocursor -quickoption 1 -autoscaling -directx"
        if ($restart) { set-shortcut -source "$destination\Scripts\restart device.ps1" -destination "$destination\Restart Device.lnk" -icon "$destination\Scripts\restart.ico" }
        if ($timesync) { set-shortcut -source "$destination\Scripts\time sync.ps1" -destination "$destination\Sync Time with aHMI Server.lnk" -icon "$destination\Scripts\sync.ico" }
        if ($autovnc) { set-shortcut -source $vnc_path -destination "$destination\aHMI Remote Connection.lnk" -arguments $vnc_args -icon "$destination\Scripts\af_gear.ico" }
        Write-Output 'Scripts and Script Shortcuts Created.'
    } else { Write-Debug 'function add-scripts called but no switch was active' }
}
#endregion | installation functions

#region | twincat specific functions
function install-tcprerequisites {
    Write-Output 'Installing TwinCAT Pre-Requisites...'
    $cert = Get-ChildItem -Path "$temp_files_path" -Recurse | Where-Object {$_.FullName -like "*$($apps.twincat.cert_name)*"} | Select-Object -ExpandProperty FullName
    $certutil = certutil -addstore -f TrustedPublisher "$cert" | Out-String
    Write-Verbose "Certification Utility Installation Results: $certutil"
    if ($certutil -like '*added to store*') { Write-Output 'TwinCAT Certificate Installed Successfully.' }
    elseif ($certutil -like '*already in store*') { Write-Output 'TwinCAT Certificate Already Installed' }
    else { Write-Error 'Certificate Failed to Install. A prompt will eventually appear that you will have to click to complete the TwinCAT Runtime installation.' }
    foreach ($driver in $apps.twincat.drivers) {
        $tc_driver_status = pnputil /enum-drivers | findstr /I $driver
        if (-not ($tc_driver_status -like "*$driver*")) {
            $driver_path = Get-ChildItem -Path "$temp_files_path" -Recurse | Where-Object {($_.FullName -like "*$driver*") -and ($_.Extension -match '.inf') -and -not ($_.PSIsContainer)} | Select-Object -ExpandProperty FullName
            Write-Verbose "$(pnputil /add-driver $driver_path /install)"
            $install_result = pnputil /enum-drivers | findstr /I $driver
            if ($install_result -like "*$driver*") { Write-Output "Driver $driver Installed Successfully." }
            else{ Write-Error "Driver $driver may have failed to install. A prompt will eventually appear that you will have to click to complete the TwinCAT Runtime installation." }
        } else { Write-Output "Driver $driver is already installed." }
    }
}
function edit-ecattopology {
    Write-Error "`n`n`n`n`nADD /s TO UNREG AND REG`n`n`n`n`n"
    Write-Output "Modifying TwinCAT Installation. This will only take a moment."
    Write-Debug "function edit-ecattopology executing ethercat topology fix."
    $ethercat_topology_fix = Get-ChildItem -Path "$temp_files_path" -Recurse | Where-Object {$_.FullName -like "*$($apps.twincat.ecat_filename)*"} | Select-Object -ExpandProperty FullName -First 1
    Write-Debug "function edit-ecattopology topology fix path: $ethercat_topology_fix"
    Write-Debug "function edit-ecattopology unregistering existing ectopology dll"
    $unreg_existing = Test-Path $apps.twincat.ecat_destination
    Write-Debug "function edit-ecattopology variable value unreg_existing $unreg_existing"
    if (-not [string]::IsNullOrWhiteSpace($ethercat_topology_fix)) {
        $workDir = 'C:\TwinCAT\Io'
        if ($unreg_existing) {
            $unreg_dll = Start-Process C:\Windows\System32\regsvr32.exe -ArgumentList "/u `"$($apps.twincat.ecat_destination)`"" -WorkingDirectory $workDir -PassThru -Wait -Verb runas
            Write-Verbose "DLL Unregistration Exit Code: $($unreg_dll.ExitCode)"
            if($unreg_dll.ExitCode -ne 0) {
                Write-Debug "function edit-ecattopology: regsvr32 (uninstall dll) exited with error $($unreg_dll.ExitCode)"
                Write-Error "Failed to Unregister Old EtherCAT Topology DLL"
            } else { Write-Output "Old EtherCAT Topology DLL Successfully Unregistered" }
        } else { Write-Warning "No existing ECTopology DLL Found. Cannot Unregister." }
        Copy-Item -Path $ethercat_topology_fix -Destination $apps.twincat.ecat_destination -Force | Out-Null
        
        $ectopology_moved = Test-Path $apps.twincat.ecat_destination
        Write-Debug "ethercat topology moved? $ectopology_moved"
        if ($ectopology_moved) {
            $register_dll = Start-Process C:\Windows\System32\regsvr32.exe -ArgumentList "`"$($apps.twincat.ecat_destination)`"" -WorkingDirectory $workDir -PassThru -Wait -Verb runas
            Write-Verbose "DLL Registration Exit Code: $($register_dll.ExitCode)"
            if($register_dll.ExitCode -ne 0) {
                Write-Debug "function edit-ecattopology: regsvr32 (install dll) exited with error $($register_dll.ExitCode)"
                Write-Error "New EtherCAT Topology DLL Failed to Register."
            } else { Write-Output "New EtherCAT Topology DLL Successfully Registered" }
        } else { Write-Error "EtherCAT Topology DLL not found in directory: $($apps.twincat.ecat_destination)" }
    } else { Write-Error "EtherCAT Topology DLL not found in directory $temp_files_path" }
    Write-Error "`n`n`n`n`nADD /s TO UNREG AND REG`n`n`n`n`n"
}
function set-tcroutes {
    $old_id = (Get-AmsNetId).ToString()
    $new_id = "$($info_prompt.device_ip.new).1.1"
    Write-Verbose "Changing AmsNetId from $old_id to $new_id"
    Set-AmsNetId -NewId $new_id | Write-Verbose
    $cred = New-Object System.Management.Automation.PSCredential ('Administrator', (ConvertTo-SecureString '1' -AsPlainText -Force))
    Add-AdsRoute -Name 'PLC' -Address $ipaddress -Credential $cred | Write-Verbose
    Test-AdsRoute 'PLC' | Write-Verbose
}
function import-nuget {
    Write-Output 'Importing the NuGet Package Provider...'
    $package_managers_path = 'C:\Program Files\PackageManagement\ProviderAssemblies'
    $min_nuget_version = '2.8.5.208'

    # check if nuget is installed
    $is_nuget_installed = Get-PackageProvider -ListAvailable | Where-Object {($_.Name -like "*nuget*") -and ($_.Version -ge $min_nuget_version)} | Out-Null
    if ([String]::IsNullOrWhiteSpace($is_nuget_installed.Version)) { Write-Output 'NuGet already installed and up-to-date enough.'; return $true }

    # check for nuget folder in script dir
    $nuget_folder = Get-ChildItem -Path $temp_files_path -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '')} | Select-Object -ExpandProperty FullName
    if (-not (Test-Path $nuget_folder)) { Write-Error 'NuGet folder not found.'; return $false }
    Write-Debug "function import-nuget nuget folder found at $nuget_folder"

    # check for nuget dll inside of nuget folder
    $nuget_dll = Get-ChildItem -Path $nuget_folder -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '.dll')} | Select-Object -ExpandProperty FullName
    if (-not (Test-Path $nuget_dll)) { Write-Error 'NuGet folder found but NuGet DLL not found.'; return $false }
    Write-Debug "function import-nuget nuget dll found at $nuget_dll"

    # move nuget folder to package manager location
    Copy-Item -Path $nuget_folder -Destination $package_managers_path -Force -Recurse | Out-Null
    $folder_moved = Get-ChildItem -Path $package_managers_path -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '')} | Select-Object -ExpandProperty FullName
    $dll_moved = Get-ChildItem -Path $package_managers_path -Recurse | Where-Object {($_.FullName -like '*nuget*') -and ($_.Extension -eq '.dll')} | Select-Object -ExpandProperty FullName
    if (-not ((Test-Path $folder_moved) -or (Test-Path $dll_moved))) { Write-Error 'NuGet folder or DLL not found in Package Provider folder.'; return $false }
    Write-Debug "function import-nuget folder dll successfully moved to $dll_moved"

    # import nuget package provider and check if installed
    $is_nuget_now_installed = Import-PackageProvider -name 'NuGet' -MinimumVersion $min_nuget_version -Force -ForceBootstrap | Out-Null
    if ([String]::IsNullOrWhiteSpace($is_nuget_now_installed.Version)) { Write-Output 'NuGet Package Provider failed to import.'; return $false }
    Write-Output 'NuGet Package Provider Successfully Imported.'
    return $true
}
function install-pscmdlets {
    Write-Output "Installing TwinCAT Powershell Modules..."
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
    $modules_installed = $true
    foreach ($cmdlet in $apps.twincat.pscmdlets) {
        Write-Output "Installing Powershell Module: $cmdlet"
        $nupkg_name = Get-ChildItem -Path "$temp_files_path" -Recurse | Where-Object {($_.FullName -like "*$cmdlet*") -and ($_.Extension -eq '.nupkg')}
        $nupkg_path = $nupkg_name | Select-Object -ExpandProperty FullName
        Write-Debug "function install-pscmdlets nupkg path: $nupkg_path"
        $destination = "$repo_path\$nupkg_name"
        Write-Debug "function install-pscmdlets destination path: $destination"
        Copy-Item -Path $nupkg_path -Destination $destination -Force
        if ($cmdlet -like '*tcxae*') { Install-Module $cmdlet -Force -AllowClobber -Scope AllUsers -Repository $repo_name -AcceptLicense }
        else { Install-Module $cmdlet -Force -AllowClobber -Scope AllUsers -Repository $repo_name }
        if ([String]::IsNullOrWhiteSpace((Get-Module $cmdlet))) { Write-Error "Powershell Module $cmdlet Failed to Install."; $modules_installed = $false }
        else { Write-Output "Powershell Module $cmdlet Installed Successfully." }
    }
    return $modules_installed
}
function install-twincat { param([switch]$is_plc)
    if (-not $is_plc) { install-tcprerequisites }               # DO NOT OVERWRITE PLC TWINCAT
    if (-not $is_plc) { install-application $apps.twincat }     # DO NOT OVERWRITE PLC TWINCAT
    $nuget_installed = import-nuget
    if ($nuget_installed) { $cmdlets_installed = install-pscmdlets }
    else { Write-Error 'NuGet not installed. Cannot install TwinCAT Powershell module without NuGet.' }
    if ($cmdlets_installed) { set-tcroutes }
    else { Write-Error 'TwinCAT Powershell module failed to install. TwinCAT Routes not auto-configured.' }
    edit-ecattopology
}
#endregion | twincat specific functions


#region | CRITICAL FUNCTIONS
function set-software { param( [switch]$applicationdesigner, [switch]$librarybrowser, [switch]$notepadpp, [switch]$ultravnc,
    [switch]$default, [switch]$twincat, [switch]$devtools, [switch]$is_server, [switch]$is_plc, [switch]$machine)
    Write-Output 'Beginning software configuration.'
    if ($is_server) {$is_client = $false}
    else {$is_client = $true}

    if ($default) { install-default }
    set-firewall -timesync:$timesync -default:$default

    # if server ip is null (not needed or not input) use device ip for ahmi server in hosts file. else use fallback ip (loopback adapter)
    Write-Debug "prompt server ip output: $($info_prompt.ahmi_server_ip.output)`nprompt device ip output: $($info_prompt.device_ip.new)"
    if (($null -ne $info_prompt.ahmi_server_ip.output) -and -not $is_server) { add-hostname -ip_addr $info_prompt.ahmi_server_ip.output -hostname $ahmi_hostname -file $hosts_file }
    elseif (($null -ne $info_prompt.device_ip.new) -and $is_server) { add-hostname -ip_addr $info_prompt.device_ip.new -hostname $ahmi_hostname -file $hosts_file }
    else { add-hostname -ip_addr $info_prompt.ahmi_server_ip.fallback -hostname $ahmi_hostname -file $hosts_file }

    if ($applicationdesigner) { install-application $apps.applicationdesigner }
    if ($librarybrowser) { install-application $apps.librarybrowser }
    if ($notepadpp) { install-application $apps.notepadpp }
    if ($ultravnc) { install-application $apps.ultravnc }
    if ($twincat) { install-twincat -is_plc:$is_plc }
    if ($devtools) { move-devtools }
    if ($machine) { 
        set-timesync -is_client:$is_client
        add-scripts -restart -timesync:$is_client -autovnc:$is_client
        set-shortcuts -machine:$machine
    }

    Write-Output 'Finished software configuration.'
}
function set-hardware { param( [switch]$hostname, [switch]$netcfg, [switch]$is_plc, [switch]$machine )
    Write-Output 'Beginning hardware configuration.'
    Write-Debug "function set-hardware netcfg:      $netcfg"
    Write-Debug "function set-hardware hostname:    $hostname"
    if ($netcfg -and (-not [string]::IsNullOrWhiteSpace($info_prompt.device_ip.new)) -and (-not [string]::IsNullOrWhiteSpace($info_prompt.device_ip.adapter)) -and ($info_prompt.device_ip.new -ne $info_prompt.device_ip.old)) {
        Write-Verbose "Begin Network Configuration"
        Write-Debug "function set-hardware network adapter $($info_prompt.device_ip.adapter) ip to be changed from $($info_prompt.device_ip.old) to $($info_prompt.device_ip.new)"
        Remove-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -PrefixOrigin 'Manual' -IncludeAllCompartments -ErrorAction Ignore | Out-Null
        New-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -IPAddress $info_prompt.device_ip.new | Out-Null
        Set-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -IPAddress $info_prompt.device_ip.new | Out-Null
        if ((Get-NetIPAddress -InterfaceAlias $info_prompt.device_ip.adapter -AddressFamily IPv4).Address -eq $info_prompt.device_ip.old) {
            Write-Output "Network Adapter Configuration Failed. Please check your network configuration to see that it has not broken."
            Write-Verbose "Network Adapter configuration on $($info_prompt.device_ip.adapter) failed to update IP address from $($info_prompt.device_ip.old) to $($info_prompt.device_ip.new)"
        } else { Write-Output "Network Configured Successfully. IP Address on $($info_prompt.device_ip.adapter) set to $($info_prompt.device_ip.new)" }
    }
    if ($machine) { 
        set-timesync -is_client:$is_client
        add-scripts -restart -timesync:$is_client -autovnc:$is_client
        set-registries -is_plc:$is_plc
        if (-not $is_plc) { set-autologin -old_username $info_prompt.autologin_info.old_username -new_username $info_prompt.autologin_info.new_username -password $info_prompt.autologin_info.password }
        set-shortcuts
    }
    # check if hostname was requested, ensure hostname is not empty, and check that hostname has changed
    if ($hostname -and (-not [string]::IsNullOrWhiteSpace($info_prompt.device_hostname.new)) -and ($info_prompt.device_hostname.new -ne $info_prompt.device_hostname.old)) {
        Write-Output "Old Device Name: $($info_prompt.device_hostname.old)"
        Write-Output "New Device Name: $($info_prompt.device_hostname.new)"
        $rename_computer = Rename-Computer -NewName $info_prompt.device_hostname.new -Force -PassThru
        Write-Debug "function set-hardware rename computer exit code: $rename_computer"
        if ($rename_computer.HasSucceeded) {
            Write-Debug "function set-hardware rename computer result: $($rename_computer.HasSucceeded)"
            Write-Output "Computer Successfully Renamed. New Name: $($rename_computer.NewComputerName)"
            Write-Verbose "Function Set-Hardware Success - Old Computer Name: $($rename_computer.OldComputerName)"
        } else {
            Write-Error "Rename Computer Function Failed." - -ErrorAction Continue
            Write-Verbose "Function Set-Hardware Failed - Old Computer Name: $($rename_computer.OldComputerName)"
            Write-Verbose "Function Set-Hardware Failed - New Computer Name: $($rename_computer.NewComputerName)"
        }
    }
    Write-Output 'Finished hardware configuration.'
}
function set-registries { param( [switch]$is_plc )
    Write-Debug "`n`n`n###########################`nBEGIN REGISTRY MODIFICATION`n###########################`n`n`n"
    $color = [Convert]::ToUInt32("FF0000FF",16)
    $colorBytes = [byte[]](0xAA,0x00,0x00,0xFF)
    for ($i=0; $i -lt 8; $i ++) { $binary += $colorBytes }
    $bgItem = Get-ChildItem -path $temp_files_path -Recurse -File | Where-Object {($_.Name -like '*background*') -and ($_.Extension -match '^\.(jpg|jpeg|png|bmp)$')} | Select-Object -First 1
    if ($null -ne $bgItem) {
        $bgPath = $bgItem.FullName
        $bgExt = $bgItem.Extension
        $user_pictures = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::MyPictures)
        $bgFinalPath = "$user_pictures\background$bgExt"
        Write-Debug "function set-registries found background item at location $bgItem"
        Write-Debug "function set-registries background item will be copied to location $bgFinalPath"
        Copy-Item -Path $bgPath -Destination $bgFinalPath -Force | Write-Debug
        set-registry -path "HKCU:\Control Panel\Desktop"                               -name "wallpaper"           -string -value $bgFinalPath # Background
        set-registry -path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization" -name "LockScreenImage"     -string -value $bgFinalPath # Lock Screen
    } else { Write-Error 'Background Image Not Found in Script Temp Location.' }
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize"     -name "AppsUseLightTheme"                -dword  -value 0       # Dark Mode
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize"     -name "SystemUsesLightTheme"             -dword  -value 0       # Dark Mode
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer"      -name "NoWinKeys"                        -dword  -value 1       # Windows Key
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer"      -name "NoDriveTypeAutoRun"               -dword  -value 255     # Disable Auto-Play
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search"                 -name "SearchboxTaskbarMode"             -dword  -value 1       # Taskbar Search Icon
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" -name "RotatingLockScreenOverlayEnabled" -dword  -value 0       # Lock Screen Apps
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" -name "RotatingLockScreenEnabled"        -dword  -value 0       # Lock Screen Apps
    set-registry -path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'     -name 'ColorPrevalence'                  -dword  -value 1       # Use accent color
    set-registry -path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'     -name 'EnableTransparency'               -dword  -value 1       # Enable Transparency
    Stop-Process -Name explorer -Force | Write-Debug
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Accent"        -name "AccentColor"                      -dword  -value $color  # Accent Color
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Accent"        -name "AccentColorMenu"                  -dword  -value $color  # Accent Color Menu
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Accent"        -name "StartColorMenu"                   -dword  -value $color  # Start Color Menu
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Accent"        -name "StartColor"                       -dword  -value $color  # Start Color
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Accent"        -name "AccentPalette"                    -binary -value $binary # Start Color
    # Start-Process -Name explorer -Force | Write-Debug
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"      -name "Hidden"                           -dword  -value 1       # Show Hidden Files
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"      -name "HideFileExt"                      -dword  -value 0       # Hide File Extensions
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"      -name "ShowCortanaButton"                -dword  -value 0       # Hide Cortana Button
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"      -name "DontPrettyPath"                   -dword  -value 1       # Show Full File Path
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\PushNotifications"      -name "ToastEnabled"                     -dword  -value 0       # Toast Notifications
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI" -name "ShowTabletKeyboard"               -dword  -value 0       # Disable On Screen Keyboard
    set-registry -path "HKLM:\SOFTWARE\Microsoft\PolicyManager\default\LockDown\AllowEdgeSwipe" -name "value"                            -dword  -value 0       # Edge Swipe
    set-registry -path "HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer"                     -name "DisableNotificationCenter"        -dword  -value 1       # Notification Center
    set-registry -path "HKCU:\Control Panel\Desktop"                                            -name "TouchGestureSetting"              -dword  -value 0       # Multi-Touch Gestures
    set-registry -path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AutoRotation"           -name "Enable"                           -dword  -value 0       # Auto Rotation
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"      -name "TaskbarAl"                        -dword  -value 0       # Taskbar Left Align
    set-registry -path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"      -name "TaskbarMn"                        -dword  -value 0       # Remove Taskbar Chat Icon
    rundll32.exe user32.dll,UpdatePerUserSystemParameters | Write-Debug
    Stop-Process -Name explorer -Force | Write-Debug
    # Start-Process -Name explorer -Force | Write-Debug
    Write-Debug "`n`n`n###########################`nEND REGISTRY MODIFICATION`n###########################`n`n`n"
}
#endregion | CRITICAL FUNCTIONS


<# BEGIN PROGRAM EXECUTION #>
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope LocalMachine -Force
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force
$ConfirmPreference = 'None'
expand-zip

#region - create popup to get installation method
$installMethodForm = New-Object System.Windows.Forms.Form
$installMethodForm.Text = "aHMI Automated Setup - Select an installation method:"
$installMethodForm.Size = New-Object System.Drawing.Size(530,190)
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
$backend_installed = test-installed $apps.ahmi_backend.installed_name $apps.ahmi_backend.installed_version
$frontend_installed = test-installed $apps.ahmi_frontend.installed_name $apps.ahmi_frontend.installed_version
if ($null -ne $backend_installed.DisplayVersion) { Write-Verbose "Current aHMI Backend Version is: $($backend_installed.DisplayName) $($backend_installed.DisplayVersion)" }
if ($null -ne $frontend_installed.DisplayVersion) { Write-Verbose "Current aHMI Optimate Frontend Version is: $($frontend_installed.DisplayName) $($frontend_installed.DisplayVersion)" }

# disable update button if ahmi frontend or backend is not installed
if (($null -eq $backend_installed) -and ($null -eq $frontend_installed)) {
    $installMethodForm.Controls["$($btn_ref[3])"].Enabled = $false    # update ahmi button
    Write-Debug "disabled update ahmi button since ahmi is not installed"
} else {
    if ($backend_installed) { $apps.ahmi_backend.installed_version = $backend_installed.DisplayVersion }
    if ($frontend_installed) { $apps.ahmi_frontend.installed_version = $backend_installed.DisplayVersion }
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
        set-software -default -applicationdesigner -librarybrowser -is_server
    }

    2 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # viewing
        set-software -default
    }

    # install-application is configured to search the execution directory for the installers when -skip_install_check is toggled.
    # if the installers are not found in the execution directory install-application will attempt to update using the embeded installers.
    3 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"         # update
        if ($backend_installed) { install-application $apps.ahmi_backend -skip_install_check }      # update backend ONLY IF it was installed originally
        if ($frontend_installed) { install-application $apps.ahmi_frontend -skip_install_check }    # update frontend ONLY IF it was installed originally
    }                                                                                               # (checked at end of region: create popup to get installation method)

    4 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # server on plc
        get-info -autologin -twincat
        Write-Verbose "Additional software to be installed: Application Designer, Library Browser, Notepad++, UltraVNC"
        set-software -default -applicationdesigner -librarybrowser -notepadpp -ultravnc -is_server -twincat -is_plc -machine
        set-hardware  -is_plc -machine
    }

    5 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # server on hmi
        get-info -twincat -device_ip -hostname -plc -autologin
        Write-Verbose "Additional software to be installed: Application Designer, Notepad++, UltraVNC, TwinCAT"
        set-software -default -applicationdesigner -notepadpp -ultravnc -twincat -is_server -machine
        set-hardware -hostname -netcfg -machine
    }

    6 { [Console]::Title = "aHMI Automated Setup - $($options[$selection]) (Administrator)"      # client
        get-info -twincat -device_ip -server_ip -hostname -plc -autologin
        Write-Verbose "Additional software to be installed: Notepad++, UltraVNC, TwinCAT"
        install-application $apps.ahmi_frontend
        install-application $apps.ahmi_servicecontroller
        set-software -notepadpp -ultravnc -twincat -machine
        set-hardware -hostname -netcfg -machine
    }

    default {
        $popup = New-Object -ComObject WScript.Shell
        $popup.popup("The application has encountered an unexpected error and has to close. Restart the application if you wish to try again.",0,"Selection Result Invalid",0+48)
        exit-application
     }
}

#region - script ending
Write-Output "Installation Assistant Finished at $(get-duration) taking $script_time to execute."
Pause
if ($selection -ge 4) { restart-device }
else { Exit }
#endregion - script ending