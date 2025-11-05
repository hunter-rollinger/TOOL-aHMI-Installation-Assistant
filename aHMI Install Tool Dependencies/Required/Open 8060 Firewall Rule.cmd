@echo off

title Add 8060 Firewall exception rule for aHMIv2 Backend for HMI %computername% 
color 1e
echo.
echo.
echo 

echo.
echo Add aHMIv2 Backend rule
netsh advfirewall firewall show rule name="aHMIv2 Backend" >nul || netsh advfirewall firewall add rule name="aHMIv2 Backend" dir=in action=allow protocol=TCP localport=8060 profile=Private,Public enable=yes

echo.
echo.

pause
exit