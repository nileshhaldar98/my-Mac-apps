@echo off
rem Removes Edit Deck from DaVinci Resolve. Your project folders and Resolve projects are kept.
del /Q "%APPDATA%\Blackmagic Design\DaVinci Resolve\Support\Fusion\Scripts\Utility\Edit Deck.lua" 2>nul
echo Edit Deck removed. Restart DaVinci Resolve.
pause
