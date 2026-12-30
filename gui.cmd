@echo off
rem Opens a small window for the everyday chores: the folders, the version check and the glyph
rem atlases' rebuild; see tools\gui.py.
setlocal
set "PY=python -I"
python -c "import tkinter" >nul 2>&1 || set "PY=py -3 -I"
%PY% "%~dp0tools\gui.py"
if errorlevel 1 (
	echo.
	pause
)
endlocal
