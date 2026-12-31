@echo off
rem Starts Path of Building with the Simplified Chinese overlay (LaunchZh.lua); nothing under
rem pob\ is modified. The script path is passed absolute on purpose: the stock launcher crashes
rem on a relative one. Run rebuild.cmd once before the first start; if pob\ is empty, unpack the
rem official portable build there first. POB_ZH_APP points at the release when it lives outside pob\.
rem   LaunchZh.cmd                 start the program
rem   LaunchZh.cmd --selftest      start, screenshot, check and close again; report in selftest\selftest.txt
setlocal
set "POB=%~dp0pob"
if exist "%~dp0build\app.txt" set /p POB=<"%~dp0build\app.txt"
if defined POB_ZH_APP set "POB=%POB_ZH_APP%"
set "EXE=%POB%\Path of Building-PoE2.exe"
if not exist "%EXE%" (
	echo No Path of Building in %POB%: unpack the official portable build there first.
	pause
	exit /b 1
)
start "" "%EXE%" "%~dp0LaunchZh.lua" %*
endlocal
