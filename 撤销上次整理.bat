@echo off
chcp 65001 >nul
wscript.exe //nologo "%~dp0launch-organizer.vbs" -Undo
