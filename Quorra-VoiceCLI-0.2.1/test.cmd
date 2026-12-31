@echo off
setlocal
cd /d "%~dp0" || exit /b 1
set "PYTHONHOME="
set "PYTHONPATH="
set "QUORRA_COMPARE=0"
if /i "%~1"=="compare" set "QUORRA_COMPARE=1"
py -3.12 -I -c "import sys;sys.exit(int(sys.maxsize < 2**32))" >nul 2>&1
if errorlevel 1 goto older
py -3.12 -I setup_local.py || goto failed
goto ready
:older
py -3.11 -I setup_local.py || goto failed
:ready
call "%~dp0voice.cmd"
if errorlevel 1 goto failed
exit /b 0
:failed
echo Check the error above. Keep the original VoiceCLI installation.
pause
exit /b 1
