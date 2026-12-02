@echo off
rem Deskline - serve the page and bridge it to the VNC server on this PC.
rem Needs: Node.js (https://nodejs.org) and a VNC server listening on 127.0.0.1:5900
rem (TightVNC or UltraVNC in service mode).
setlocal
cd /d "%~dp0.."

where node >nul 2>nul
if errorlevel 1 (
  echo Node.js was not found. Install it from https://nodejs.org/ and run this again.
  pause
  exit /b 1
)

if not exist node_modules (
  echo Installing the one dependency...
  call npm install
  if errorlevel 1 (
    echo npm install failed.
    pause
    exit /b 1
  )
)

set "VNC_HOST=127.0.0.1"
set "VNC_PORT=5900"
set "PORT=3011"

echo.
echo Deskline will be at http://localhost:3011
echo It expects a VNC server on %VNC_HOST%:%VNC_PORT% - TightVNC or UltraVNC in service mode.
echo Leave this window open; closing it stops the bridge.
echo.

start "" /b powershell -NoProfile -WindowStyle Hidden -Command "Start-Sleep -Seconds 2; Start-Process 'http://localhost:3011'"
node server.js

echo.
echo The bridge stopped.
pause
