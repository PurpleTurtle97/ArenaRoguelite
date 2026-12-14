@echo off
rem Opens Arena Roguelite in the Godot 4.8 editor.
title Arena Roguelite - editor
call "%~dp0launcher\godot.cmd" || exit /b 1
start "" "%GODOT%" --editor --path "%~dp0."
exit /b 0
