@echo off & setlocal

:-------------------------Mxt_Update.bat_V1.1------------------------
:------------------------------------------------------------

set RESULT_FILE=%TEMP%\mpt\%1


::===============================================================
:: UNC paths are not supported 
:: use pushd to create a network drive
:: %dp0 stands for the drive and path of the 0th batch-file argument that is always the batch-file itself.
:: The ~ removes potential surrounding quotes.
::===============================================================
pushd "%~dp0"

SET /A ERRNO=0 

:: config-file
set config_file=12059219_004.xcfg


cls
echo.
color 07

echo *************************************************
echo ***
echo *** ATMEL USB Programmierung startet
echo ***
echo *************************************************
echo *************************************************
echo ***
echo *** Zum Fortfahren bitte Taste druecken
echo ***
echo *************************************************
::pause >nul 2>nul

:LOOP

color 07
::MxtUpdater.exe -ld
::echo errorlevel: %ERRORLEVEL%

MxtUpdater.exe -ld=1 -c
echo errorlevel: %ERRORLEVEL%

if %ERRORLEVEL% == -1 (
color 0C
echo.
echo *************************************************
echo ***
echo *** Kein Controller erkannt.
echo *** Bitte Verbindung ueberpruefen.
echo ***
echo *** Um Vorgang zu wiederholen bitte Taste druecken
echo ***
echo *************************************************
::pause
::goto LOOP
echo RESULT=-1 > %RESULT_FILE%
ECHO MESSAGE=*** Kein Controller erkannt! *** >> %RESULT_FILE%
SET A/ ERRNO=-1 
goto END
)

MxtUpdater.exe -ld=2 -c
echo errorlevel: %ERRORLEVEL%

if %ERRORLEVEL% == 0 (
color 0C
echo.
echo *************************************************
echo ***
echo *** Zwei oder mehr Controller erkannt.
echo *** Bitte nur einen Controler anstecken!
echo ***
echo *** Um Vorgang zu wiederholen bitte Taste druecken
echo ***
echo *************************************************
::pause
::goto LOOP
echo RESULT=-2 > %RESULT_FILE%
ECHO MESSAGE=*** Zwei oder mehr Controller erkannt! *** >> %RESULT_FILE%
SET A/ ERRNO=-2 
goto END
)


cls
echo.
color 07

echo *************************************************
echo *** Programmierung startet...
echo *************************************************
echo.

::MxtUpdater.exe -wxv %config_file%

mXT_2v3.exe
echo errorlevel: %ERRORLEVEL%
if %ERRORLEVEL% == 0 (
echo.
echo *************************************************
echo *** mXT Version 2.3
echo *************************************************
MxtUpdater.exe -wxv %config_file%
) else if %ERRORLEVEL% == 1 (
echo.
echo *************************************************
echo *** mXT Version != 2.3
echo *************************************************
MxtUpdater.exe mXT2952T2_0x03_2.3.AC_PROD.ENC  %config_file%
)

echo errorlevel: %ERRORLEVEL%

if %ERRORLEVEL% == 0 (
color 0A
echo.
echo *************************************************
echo ***
echo *** Update Erfolgreich
echo ***
echo *** Zum Fortfahren bitte Taste druecken
echo ***
echo *************************************************
echo RESULT=0 > %RESULT_FILE%
ECHO MESSAGE=*** Update Erfolgreich *** >> %RESULT_FILE%
SET A/ ERRNO=0 
goto END

) else if %ERRORLEVEL% == -1 (
color 0C
echo.
echo *************************************************
echo ***
echo *** Update fehlgeschlagen
echo ***
echo *** Um Vorgang zu wiederholen bitte Taste druecken
echo ***
echo *************************************************
echo RESULT=-4 > %RESULT_FILE%
ECHO MESSAGE=*** Update fehlgeschlagen *** >> %RESULT_FILE%
SET A/ ERRNO=-4 
goto END
)


::pause >nul 2>nul
::goto LOOP

:END
::===============================================================
:: pop the directory from the path
::===============================================================
popd
::pause
exit /b %ERRNO%
