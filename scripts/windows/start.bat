@echo off
rem FluH adaptive launcher (ASCII only to avoid codepage issues)
rem Order: find Kikoeru next to the app -> read its real port -> start it if closed -> start FluH.
rem Port is never assumed: it is read from Kikoeru\config\config.json so a user who
rem changed listenPort does not get a second, empty server started on 18889.
setlocal enabledelayedexpansion

set "HERE=%~dp0"
set "CLIENT=%HERE%..\..\KikoFlu.exe"
if not exist "%CLIENT%" set "CLIENT=%HERE%..\KikoFlu.exe"
if not exist "%CLIENT%" (
  echo [FluH] client exe not found near %HERE%
  pause
  exit /b 1
)

set "KIKOERU="
for %%D in ("%HERE%..\..\Kikoeru" "%HERE%..\Kikoeru" "%HERE%Kikoeru") do (
  if exist "%%~fD\kikoeru-express.exe" set "KIKOERU=%%~fD"
)

set "PORT="
if defined KIKOERU (
  if exist "%KIKOERU%\config\config.json" (
    for /f "tokens=2 delims=:, " %%P in ('findstr /r /c:"listenPort" "%KIKOERU%\config\config.json"') do (
      set "PORT=%%P"
    )
  )
)
if not defined PORT set "PORT=18891"

if defined KIKOERU (
  netstat -ano | findstr /r /c:":%PORT% .*LISTENING" >nul 2>&1
  if errorlevel 1 (
    echo [FluH] starting local library service on port %PORT% ...
    if exist "%KIKOERU%\ensure_kikoeru.bat" (
      call "%KIKOERU%\ensure_kikoeru.bat"
    ) else (
      start "" /d "%KIKOERU%" "%KIKOERU%\kikoeru-express.exe"
    )
    timeout /t 3 /nobreak >nul
  ) else (
    echo [FluH] local library service already listening on port %PORT%
  )
) else (
  echo [FluH] Kikoeru folder not found, client will run in online-only mode
)

start "" "%CLIENT%"
exit /b 0
