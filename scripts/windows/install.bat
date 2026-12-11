@echo off
rem FluH first-run helper (ASCII only). Safe to run repeatedly.
setlocal enabledelayedexpansion

echo ============================================
echo  FluH V0.5.1 - first run check
echo ============================================

set "PORT=18891"
set "ROOT=%~dp0..\.."
set "KIKO=%ROOT%\Kikoeru"

if not exist "%KIKO%\kikoeru-express.exe" (
  echo [x] Kikoeru server not found at %KIKO%
  echo     Expected layout:  KikoFlu.exe  +  Kikoeru\kikoeru-express.exe
  goto :end
)
echo [ok] Kikoeru found

if not exist "%KIKO%\config\config.json" (
  echo [x] config.json missing, cannot continue
  goto :end
)
echo [ok] config.json found

netstat -ano | findstr /r /c:":%PORT% " >nul 2>&1
if errorlevel 1 (
  echo [ok] port %PORT% is free
) else (
  echo [!] port %PORT% is already in use - change listenPort in Kikoeru\config\config.json
)

echo.
echo Adding firewall rule for TCP %PORT% (needs admin, failure is OK)
netsh advfirewall firewall add rule name="FluH Local Library %PORT%" dir=in action=allow protocol=TCP localport=%PORT% >nul 2>&1
if errorlevel 1 (
  echo [!] firewall rule not added - right click this file and "Run as administrator"
) else (
  echo [ok] firewall rule added
)

echo.
echo LAN addresses of this machine:
for /f "tokens=2 delims=:" %%A in ('ipconfig ^| findstr /c:"IPv4"') do (
  set "IP=%%A"
  set "IP=!IP: =!"
  echo    http://!IP!:%PORT%
)

:end
echo.
pause
