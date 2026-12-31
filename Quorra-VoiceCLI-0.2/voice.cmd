@echo off
setlocal
if not exist "%~dp0.venv\Scripts\python.exe" (echo Run test.cmd first. & exit /b 1)
set "HF_HUB_OFFLINE=1"
if "%~1"=="" (
  "%~dp0.venv\Scripts\python.exe" "%~dp0speech_local.py"
) else (
  "%~dp0.venv\Scripts\python.exe" "%~dp0voice.py" %*
)
