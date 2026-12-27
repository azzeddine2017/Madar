@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

set "VERSION=0.5.0-alpha"
if not "%~1"=="" set "VERSION=%~1"

echo ====================================================================
echo   Madar Release Packaging Tool [Madar %VERSION%]
echo   - Packaging Full SDK, AI Engine, MadarSentinel, MadarAegis, Tools
echo ====================================================================

set "PKG_NAME=madar-%VERSION%-windows-x64"
set "ROOT=%~dp0..\"
set "DIST_DIR=%ROOT%dist"
set "STAGE_DIR=%DIST_DIR%\%PKG_NAME%"
set "ZIP_FILE=%DIST_DIR%\%PKG_NAME%.zip"

echo [1/11] Cleaning existing staging directory...
if exist "%STAGE_DIR%" rmdir /s /q "%STAGE_DIR%"
if exist "%ZIP_FILE%" del /f /q "%ZIP_FILE%"
if not exist "%DIST_DIR%" mkdir "%DIST_DIR%"

echo [2/11] Packaging Core Binaries (bin\) and Libraries (lib\)...
mkdir "%STAGE_DIR%\bin"
mkdir "%STAGE_DIR%\lib"
if not exist "%ROOT%bin\ring.exe" (
    echo [ERROR] ring.exe not found in bin! Please build first.
    exit /b 1
)
xcopy /s /e /y /q "%ROOT%bin\*" "%STAGE_DIR%\bin\" >nul
for %%E in (obj ilk pdb idb exp tlog lastbuildstate ipdb iobj) do (
    del /s /q /f "%STAGE_DIR%\bin\*.%%E" 2>nul
)

if exist "%ROOT%lib\*" xcopy /s /e /y /q "%ROOT%lib\*" "%STAGE_DIR%\lib\" >nul
for %%E in (obj ilk exp pdb idb tlog) do (
    del /s /q /f "%STAGE_DIR%\lib\*.%%E" 2>nul
)

echo [3/11] Packaging C Core Runtime Source ^& Build Scripts (language\)...
mkdir "%STAGE_DIR%\language"
xcopy /s /e /y /q "%ROOT%language\*" "%STAGE_DIR%\language\" >nul
for %%E in (obj ilk pdb idb exp tlog lastbuildstate ipdb iobj pch) do (
    del /s /q /f "%STAGE_DIR%\language\*.%%E" 2>nul
)

echo [4/11] Packaging Extensions Source ^& Binaries (extensions\)...
mkdir "%STAGE_DIR%\extensions"
xcopy /s /e /y /q "%ROOT%extensions\*" "%STAGE_DIR%\extensions\" >nul
for %%E in (obj ilk pdb idb exp tlog lastbuildstate ipdb iobj pch) do (
    del /s /q /f "%STAGE_DIR%\extensions\*.%%E" 2>nul
)
for /d /r "%STAGE_DIR%\extensions" %%D in (CMakeFiles .vs __pycache__) do (
    if exist "%%D" rmdir /s /q "%%D" 2>nul
)

echo [5/11] Packaging Standard ^& AI Libraries (libraries\)...
mkdir "%STAGE_DIR%\libraries"
xcopy /s /e /y /q "%ROOT%libraries\*" "%STAGE_DIR%\libraries\" >nul
for /d /r "%STAGE_DIR%\libraries" %%D in (CMakeFiles .vs __pycache__) do (
    if exist "%%D" rmdir /s /q "%%D" 2>nul
)

echo [6/11] Packaging Interactive Colab ^& Jupyter Notebooks (notebooks\)...
mkdir "%STAGE_DIR%\notebooks"
if exist "%ROOT%notebooks\*" xcopy /s /e /y /q "%ROOT%notebooks\*" "%STAGE_DIR%\notebooks\" >nul
del /s /q /f "%STAGE_DIR%\notebooks\*.pyc" 2>nul
if exist "%STAGE_DIR%\notebooks\.ipynb_checkpoints" rmdir /s /q "%STAGE_DIR%\notebooks\.ipynb_checkpoints"

echo [7/11] Packaging Clean Datasets (data\)...
mkdir "%STAGE_DIR%\data"
if exist "%ROOT%data\*" xcopy /s /e /y /q "%ROOT%data\*" "%STAGE_DIR%\data\" >nul
for %%E in (vec idx meta tmp log) do (
    del /s /q /f "%STAGE_DIR%\data\*.%%E" 2>nul
)

echo [8/11] Packaging Developer Tools ^& Scripts (tools\)...
mkdir "%STAGE_DIR%\tools"
xcopy /s /e /y /q "%ROOT%tools\*" "%STAGE_DIR%\tools\" >nul
for %%E in (obj ilk pdb idb exp pyc tlog) do (
    del /s /q /f "%STAGE_DIR%\tools\*.%%E" 2>nul
)
if exist "%STAGE_DIR%\tools\__pycache__" rmdir /s /q "%STAGE_DIR%\tools\__pycache__"
if exist "%STAGE_DIR%\tools\agent_memory.bin" del /f /q "%STAGE_DIR%\tools\agent_memory.bin"

echo [9/11] Packaging Examples (Sanitized), Tests, Docs, Models, and Adapters...
mkdir "%STAGE_DIR%\examples"
xcopy /s /e /y /q "%ROOT%examples\*" "%STAGE_DIR%\examples\" >nul
call :CleanExampleRuntime

mkdir "%STAGE_DIR%\tests"
xcopy /s /e /y /q "%ROOT%tests\*" "%STAGE_DIR%\tests\" >nul

mkdir "%STAGE_DIR%\docs"
xcopy /s /e /y /q "%ROOT%docs\*" "%STAGE_DIR%\docs\" >nul

mkdir "%STAGE_DIR%\models"
if exist "%ROOT%models\README.md" copy /y "%ROOT%models\README.md" "%STAGE_DIR%\models\" >nul
if exist "%ROOT%models\.gitkeep" copy /y "%ROOT%models\.gitkeep" "%STAGE_DIR%\models\" >nul

mkdir "%STAGE_DIR%\adapters"
if exist "%ROOT%adapters\README.md" copy /y "%ROOT%adapters\README.md" "%STAGE_DIR%\adapters\" >nul
if exist "%ROOT%adapters\.gitkeep" copy /y "%ROOT%adapters\.gitkeep" "%STAGE_DIR%\adapters\" >nul

for %%F in (README.md LICENSE CHANGELOG.md RingCMD.bat AgentCodeGear_EN.md) do (
    if exist "%ROOT%%%F" copy /y "%ROOT%%%F" "%STAGE_DIR%\" >nul
)

echo [10/11] Running Staged Release Smoke Tests (No Known Issues Gate)...
pushd "%STAGE_DIR%\examples\MadarAegis\tests"
..\..\..\bin\ring.exe run_all_tests.ring
if errorlevel 1 (
    popd
    echo [ERROR] Staged MadarAegis tests FAILED! Aborting release packaging.
    exit /b 1
)
popd

if exist "%STAGE_DIR%\examples\MadarSentinel\tests\test_sentinel_app.ring" (
    pushd "%STAGE_DIR%\examples\MadarSentinel\tests"
    ..\..\..\bin\ring.exe test_sentinel_app.ring
    if errorlevel 1 (
        popd
        echo [ERROR] Staged MadarSentinel smoke test FAILED! Aborting release packaging.
        exit /b 1
    )
    popd
)

if exist "%STAGE_DIR%\libraries\madar_opt\tests\test_opt.ring" (
    pushd "%STAGE_DIR%\libraries\madar_opt\tests"
    ..\..\..\bin\ring.exe test_opt.ring
    if errorlevel 1 (
        popd
        echo [ERROR] Staged MadarOpt smoke test FAILED! Aborting release packaging.
        exit /b 1
    )
    popd
)

REM Re-clean any test artifacts generated during staged verification
call :CleanExampleRuntime

for %%I in ("%~dp0..") do set "ROOT=%%~fI\"

echo [11/11] Creating ZIP archive (%PKG_NAME%.zip)...
pushd "%DIST_DIR%"
powershell -NoProfile -Command "Compress-Archive -Path '%PKG_NAME%' -DestinationPath '%PKG_NAME%.zip' -Force"
set "ZIP_ERR=%errorlevel%"
popd

if not "%ZIP_ERR%"=="0" (
    echo [ERROR] Failed to create ZIP archive!
    exit /b 1
)

if exist "%ZIP_FILE%" (
    for %%A in ("%ZIP_FILE%") do set "ZIP_SIZE=%%~zA"
    echo.
    echo ====================================================================
    echo   [SUCCESS] Full SDK Release package created and verified!
    echo   Archive : %ZIP_FILE% [!ZIP_SIZE! bytes]
    echo   Staging : %STAGE_DIR%
    echo ====================================================================
) else (
    echo [ERROR] ZIP archive missing after compression!
    exit /b 1
)