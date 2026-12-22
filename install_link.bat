@echo off
if "%~1"=="" (
  echo Usage: install_link.bat "C:\Path\To\GodotProject"
  exit /b 1
)

set "PROJECT_DIR=%~1"
set "SOURCE_ADDON=%~dp0addons\walow_agent"
set "TARGET_ADDON=%PROJECT_DIR%\addons\walow_agent"

if not exist "%PROJECT_DIR%\addons" mkdir "%PROJECT_DIR%\addons"
if exist "%TARGET_ADDON%" rmdir /s /q "%TARGET_ADDON%"

mklink /J "%TARGET_ADDON%" "%SOURCE_ADDON%"
echo Linked WALOW Agent to %TARGET_ADDON%
