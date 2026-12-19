@echo off
setlocal
cd /d "%~dp0"
if exist "..\..\bin\ring.exe" (
    "..\..\bin\ring.exe" aegis.ring %*
) else (
    ring aegis.ring %*
)
endlocal
