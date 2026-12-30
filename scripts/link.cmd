@echo off
rem Double-click: links every Shards folder into the game (link.ps1). Close the game first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0link.ps1" %*
echo.
if errorlevel 1 (echo Something went wrong, see above.) else (echo Done. Start the game now, a /reload is not enough for new folders.)
pause
