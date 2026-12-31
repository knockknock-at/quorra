@echo off
setlocal
cd /d "%~dp0" || exit /b 1
set "PYTHONHOME="
set "PYTHONPATH="
set "QUORRA_COMPARE=0"
py -3.12 -I -c "import sys;sys.exit(int(sys.maxsize < 2**32))" >nul 2>&1
if errorlevel 1 goto older
py -3.12 -I setup_local.py || goto failed
goto ready
:older
py -3.11 -I setup_local.py || goto failed
:ready
set "ROOT=%LOCALAPPDATA%\Quorra\VoiceCLI-021"
set "ENVNAME="
set /p "ENVNAME="<"%ROOT%\runtime.txt"
set "HF_HUB_OFFLINE=1"
set "PYTHONDONTWRITEBYTECODE=1"
start "" "%ROOT%\%ENVNAME%\Scripts\pythonw.exe" "%~dp0launch.pyw" || goto failed
exit /b 0
:failed
echo Quorra could not start. See the error above.
pause
exit /b 1
