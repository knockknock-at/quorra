@echo off
powershell -NoProfile -Command "$d=Join-Path $env:LOCALAPPDATA 'VoiceCLI'; $p=[Environment]::GetEnvironmentVariable('Path','User'); [Environment]::SetEnvironmentVariable('Path',(($p -split ';' | Where-Object {$_ -and $_ -ne $d}) -join ';'),'User')"
cd /d "%TEMP%"
rmdir /s /q "%LOCALAPPDATA%\VoiceCLI"
