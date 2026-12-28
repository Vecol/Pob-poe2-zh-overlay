@echo off
rem Starts Path of Building with the Simplified Chinese overlay (translate\LaunchZh.lua); nothing under
rem src\ or runtime\ is modified. The script path is passed absolute on purpose: the stock launcher
rem crashes on a relative one. Run translate\rebuild.cmd once before the first start.
rem   LaunchZh.cmd                 start the program
rem   LaunchZh.cmd --selftest      start, screenshot, check and close again; report in selftest\selftest.txt
setlocal
set "OVERLAY=%~dp0"
set "EXE=%OVERLAY%..\runtime\Path{space}of{space}Building-PoE2.exe"
if not exist "%EXE%" set "EXE=%OVERLAY%..\runtime\Path of Building-PoE2.exe"
start "" "%EXE%" "%OVERLAY%LaunchZh.lua" %*
endlocal
