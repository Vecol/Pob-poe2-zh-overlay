@echo off
rem Packs the ready-to-run release zip into build\release\; see tools\make_release.py.
rem Run rebuild.cmd first: the zip carries the build\zh data as it stands.
setlocal
set "PY=python -I"
python --version >nul 2>&1 || set "PY=py -3 -I"
%PY% "%~dp0tools\make_release.py"
if errorlevel 1 (
	echo.
	pause
)
endlocal
