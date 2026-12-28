@echo off
rem Runs the font plan-B spike with the stock PoB2 launcher (nothing under src/ or runtime/ is modified).
rem Results: out\result.txt next to this file; screenshot under runtime\SimpleGraphic\Screenshots.
setlocal
set "SPIKE=%~dp0FontSpike.lua"
set "EXE=%~dp0..\..\runtime\Path of Building-PoE2.exe"
if not exist "%EXE%" set "EXE=%~dp0..\..\runtime\Path{space}of{space}Building-PoE2.exe"
pushd "%~dp0..\..\runtime"
start "" "%EXE%" "%SPIKE%"
popd
endlocal
