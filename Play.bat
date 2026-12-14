@echo off
rem Launches Arena Roguelite straight into the game (Godot 4.8, no editor).
rem Pass a scene to open it instead, e.g. Play.bat res://scenes/main.tscn
title Arena Roguelite
call "%~dp0launcher\godot.cmd" || exit /b 1
start "" "%GODOT%" --path "%~dp0." %1
exit /b 0
