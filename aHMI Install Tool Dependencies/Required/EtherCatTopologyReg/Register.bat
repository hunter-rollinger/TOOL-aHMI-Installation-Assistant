:: Register the 64-bit EcTopology.x64.dll for aHMI
TITLE EcTopology.x64.dll Registration !!

:: Unregister previous DLL (ignore errors if it fails)
C:\Windows\System32\regsvr32.exe /u /s C:\TwinCAT\Io\EcTopology.dll || echo "Unregister failed, continuing..."

:: Copy the 64-bit DLL from the batch file folder
Copy "%~dp0EcTopology.x64.dll" C:\TwinCAT\Io\EcTopology.dll /y

:: Re-register the 64-bit DLL
C:\Windows\System32\regsvr32.exe /s C:\TwinCAT\Io\EcTopology.dll || echo "Register failed, continuing..."

:: YOU MUST REBOOT THE PC!!