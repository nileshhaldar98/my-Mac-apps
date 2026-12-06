@echo off
rem Installs Edit Deck into DaVinci Resolve's Scripts menu (Workspace > Scripts > Edit Deck). No admin needed.
set "DEST=%APPDATA%\Blackmagic Design\DaVinci Resolve\Support\Fusion\Scripts\Utility"
if not exist "%DEST%" mkdir "%DEST%"
copy /Y "%~dp0Edit Deck.lua" "%DEST%\Edit Deck.lua" >nul
if errorlevel 1 (echo Couldn't copy Edit Deck.lua. Unzip the whole download first. & pause & exit /b 1)
echo Installed to: %DEST%
echo Open DaVinci Resolve, then Workspace ^> Scripts ^> Edit Deck.
echo (If Resolve was open, restart it once.)
pause
