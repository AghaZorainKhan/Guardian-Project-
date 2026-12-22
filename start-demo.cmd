@echo off
cd /d "%~dp0"
set HOST=0.0.0.0
echo Guardian classroom demo on port 8080. Use a private network and test data.
ipconfig | findstr IPv4
echo Enter http://YOUR-IP:8080 in Guardian settings. Ctrl+C stops the server.
where py >nul 2>nul
if errorlevel 1 (python server/app.py) else (py -3 server/app.py)
pause
