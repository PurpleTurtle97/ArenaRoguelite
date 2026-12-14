@echo off
rem Finds Godot 4.8 for this project and returns it in GODOT. Used by Play.bat and
rem "Open in Godot editor.bat" (call it, then use %GODOT%).
rem  - Godot lives in the project's engine\ folder. If it isn't there yet, it is
rem    unpacked from the official zip in Downloads (Godot_v4.8-stable_win64.exe.zip).
rem  - Assets are (re)imported with Godot when IMPORT_STAMP below changes: bump it
rem    whenever an update adds or changes models, textures or sounds.
setlocal EnableDelayedExpansion
set "WANT=4.8"
set "IMPORT_STAMP=4.8-2026-12-14d"
set "PROJ=%~dp0.."
set "ENGINE=%~dp0..\engine"
set "GODOT="

call :find
if not defined GODOT (
  set "ZIP="
  for %%F in ("%USERPROFILE%\Downloads\Godot_v%WANT%-*win64*.zip") do set "ZIP=%%~fF"
  if defined ZIP (
    echo Installing Godot %WANT% into the project's engine folder, from:
    echo   !ZIP!
    if not exist "%ENGINE%" mkdir "%ENGINE%"
    tar -xf "!ZIP!" -C "%ENGINE%" 2>nul
    call :find
    if not defined GODOT powershell -NoProfile -Command "Expand-Archive -Force -LiteralPath '!ZIP!' -DestinationPath '%ENGINE%'"
    call :find
  )
)
if not defined GODOT (
  echo.
  echo Godot %WANT% is not installed for this project yet.
  echo Download "Godot_v%WANT%-stable_win64.exe.zip" ^(the standard Windows version^)
  echo into your Downloads folder, then run this again - it installs itself.
  start "" "https://godotengine.org/download/windows/"
  pause
  exit /b 1
)

set "GODOTC=!GODOT:_win64.exe=_win64_console.exe!"
if not exist "!GODOTC!" set "GODOTC=!GODOT!"
set "STAMP_FILE=%PROJ%\.godot\import_stamp.txt"
set "HAVE="
if exist "%STAMP_FILE%" set /p HAVE=<"%STAMP_FILE%"
if not "!HAVE!"=="%IMPORT_STAMP%" (
  echo Importing game assets with Godot %WANT% - only after updates, takes about a minute...
  "!GODOTC!" --headless --import --path "%PROJ%" >"%PROJ%\import_log.txt" 2>&1
  if not exist "%PROJ%\.godot" mkdir "%PROJ%\.godot"
  >"%STAMP_FILE%" echo %IMPORT_STAMP%
  echo Done.
)
endlocal & set "GODOT=%GODOT%"
exit /b 0

:find
set "GODOT="
for %%F in ("%ENGINE%\Godot_v%WANT%-*_win64.exe") do (
  echo %%~nxF| findstr /i "console" >nul || set "GODOT=%%~fF"
)
exit /b 0
