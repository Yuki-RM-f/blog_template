@echo off
setlocal

call "%~dp0start-site.cmd" -NoBrowser
if errorlevel 1 exit /b %errorlevel%

set "PYTHON_BIN=%~dp0.venv\Scripts\python.exe"
if not exist "%PYTHON_BIN%" set "PYTHON_BIN=python"

pushd "%~dp0"
echo Static site: http://127.0.0.1:8000/
echo Self API:    http://127.0.0.1:5000/api/chat
"%PYTHON_BIN%" -m http.server 8000
popd
