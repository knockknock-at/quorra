@echo off
setlocal
set "DEST=%LOCALAPPDATA%\VoiceCLI"
where py >nul 2>nul || (echo Install Python 3.11 or 3.12 from python.org first. & pause & exit /b 1)
mkdir "%DEST%" 2>nul
copy /y "%~dp0voice.py" "%DEST%\" >nul
copy /y "%~dp0listen.ps1" "%DEST%\" >nul
copy /y "%~dp0voice.cmd" "%DEST%\" >nul
copy /y "%~dp0uninstall.cmd" "%DEST%\" >nul
py -3 -m venv "%DEST%\venv" || goto fail
"%DEST%\venv\Scripts\python.exe" -m pip install pywinpty pywin32 || goto fail
powershell -NoProfile -Command "$p=[Environment]::GetEnvironmentVariable('Path','User'); $d=Join-Path $env:LOCALAPPDATA 'VoiceCLI'; if (($p -split ';') -notcontains $d) {[Environment]::SetEnvironmentVariable('Path',(([string]$p).TrimEnd(';')+';'+$d),'User')}" || goto fail
echo Installed. Open a NEW terminal and run voice cmd
pause
exit /b 0
:fail
echo Installation failed. See errors above.
pause
exit /b 1
