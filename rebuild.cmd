@echo off
rem Rebuilds translate\build\ from the local game installation; see tools\build_zh.py for the steps.
rem   rebuild.cmd                               the game folder is remembered, or the only WeGame library is used
rem   rebuild.cmd --game "D:\WeGameApps\rail_apps\<game>" [--no-extract] [--font <ttf|otf|ttc>]
rem The output also goes to build\rebuild.log.
setlocal
set "PY=python -I"
python --version >nul 2>&1 || set "PY=py -3 -I"
%PY% "%~dp0tools\build_zh.py" %*
if errorlevel 1 (
	echo.
	echo Rebuild failed. The log is in build\rebuild.log.
	pause
)
endlocal
