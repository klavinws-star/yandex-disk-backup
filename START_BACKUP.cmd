@echo off
chcp 65001 >nul
cd /d "%~dp0"
title CloudVault - Yandex Disk Backup
color 0B
echo.
echo   CLOUDVAULT   /   YANDEX DISK BACKUP
echo   ------------------------------------
echo   Lossless export  ^|  Streaming ZIP
echo.
if not exist rclone.exe (
  echo Run SETUP.cmd first.
  goto end
)
rclone.exe listremotes --config "%~dp0rclone.conf" | findstr /x /c:"ydisk:" >nul
if errorlevel 1 (
  echo Authorize your Yandex Disk in the browser.
  rclone.exe config create ydisk yandex --no-output --config "%~dp0rclone.conf"
  if errorlevel 1 goto end
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0backup.ps1"
:end
pause
