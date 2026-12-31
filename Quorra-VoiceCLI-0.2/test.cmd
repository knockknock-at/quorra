@echo off
setlocal
cd /d "%~dp0" || exit /b 1
set "QUORRA_COMPARE=0"
if /i "%~1"=="compare" set "QUORRA_COMPARE=1"
if exist ".venv\Scripts\python.exe" goto deps
py -3.12 -m venv .venv || py -3.11 -m venv .venv || goto failed
:deps
set "PY=.venv\Scripts\python.exe"
if exist ".venv\ready.flag" goto models
"%PY%" -m pip install --only-binary=:all: "faster-whisper>=1.1,<2" "sounddevice>=0.5,<1" numpy pywinpty pywin32 || goto failed
echo ready>".venv\ready.flag"
:models
if exist ".venv\models%QUORRA_COMPARE%.flag" goto test
"%PY%" speech_local.py --setup || goto failed
echo ready>".venv\models%QUORRA_COMPARE%.flag"
:test
set "HF_HUB_OFFLINE=1"
"%PY%" speech_local.py || goto failed
exit /b 0
:failed
echo Setup or microphone test failed. Check the message above.
pause
exit /b 1
