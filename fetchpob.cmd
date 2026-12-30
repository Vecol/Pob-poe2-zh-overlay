@echo off
rem Downloads the pinned Path of Building release into pob\; see tools\fetch_pob.py.
rem   fetchpob.cmd               download and unpack unless pob\ is populated already
rem   fetchpob.cmd --force       download and unpack again
rem   fetchpob.cmd --zip FILE    unpack a release archive that was downloaded by hand
setlocal
set "PY=python -I"
python --version >nul 2>&1 || set "PY=py -3 -I"
%PY% "%~dp0tools\fetch_pob.py" %*
if errorlevel 1 (
	echo.
	echo Fetch failed.
	pause
)
endlocal
