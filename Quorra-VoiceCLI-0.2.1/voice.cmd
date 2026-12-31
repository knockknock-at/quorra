@echo off
setlocal
set "PYTHONHOME="
set "PYTHONPATH="
set "ROOT=%LOCALAPPDATA%\Quorra\VoiceCLI-021"
set "ENVNAME="
if not exist "%ROOT%\runtime.txt" goto missing
set /p "ENVNAME="<"%ROOT%\runtime.txt"
set "PY=%ROOT%\%ENVNAME%\Scripts\python.exe"
if not exist "%PY%" goto missing
set "HF_HUB_OFFLINE=1"
if "%~1"=="" (
  "%PY%" "%~dp0speech_local.py"
) else (
  "%PY%" "%~dp0voice.py" %*
)
exit /b %errorlevel%
:missing
echo Run test.cmd first.
exit /b 1
