@echo off
rem Checks everything rebuild.cmd needs and says how to fix what is missing; see tools\check_env.py.
rem The Oodle decoder, build\ooz\libooz.dll, is downloaded on first use.
rem   checkenv.cmd [--game "D:\WeGameApps\rail_apps\<game>"] [--font <ttf|otf|ttc>] [--oodle <dll>]
setlocal
set "PY=python -I"
python --version >nul 2>&1 || set "PY=py -3 -I"
%PY% "%~dp0tools\check_env.py" %*
echo.
pause
endlocal
