@echo off
rem First install for players: download the latest PoB Community portable build into pob\ and
rem unpack it there. Downloads with curl, falls back to PowerShell; unpacks with System32's tar,
rem falls back to PowerShell. No Python, no game installation needed on this machine. Afterwards
rem PoB keeps itself up to date. If both downloaders fail, fetch the Portable zip by hand from
rem the releases page and unpack it into pob\ yourself.
setlocal
set "POB=%~dp0pob"
if exist "%POB%\Launch.lua" (
	echo pob\ already holds Path of Building: double-click LaunchZh.cmd to play.
	echo To update an old installation to a new release, run the update script from the new zip instead.
	pause
	exit /b 0
)
set "URL=https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/latest/download/PathOfBuildingCommunity-PoE2-Portable.zip"
set "ZIP=%TEMP%\PathOfBuildingCommunity-PoE2-Portable.zip"
echo Downloading the PoB portable build, about 470 MB ...
call :download "%URL%" "%ZIP%" || goto :dlfail
echo Unpacking into pob\ ...
call :unpack "%ZIP%" "%POB%" || goto :unpackfail
del "%ZIP%" 2>nul
echo Done. Double-click LaunchZh.cmd to start Path of Building in Chinese.
pause
exit /b 0
:dlfail
echo Download failed. Download the Portable zip by hand from
echo   %URL%
echo and unpack it into %POB%, then double-click LaunchZh.cmd.
pause
exit /b 1
:unpackfail
echo Unpack failed: is "%ZIP%" a PoB portable zip? Nothing else was changed.
pause
exit /b 1

:download url target
rem curl first (fast, shows progress); PowerShell as the fallback, with TLS 1.2 pinned because
rem PowerShell 5.1 defaults to protocols some CDNs refuse.
set "target=%~2"
set "source=%~1"
where curl >nul 2>nul && curl -L --retry 3 --retry-delay 3 -o "%target%" "%source%" && exit /b 0
powershell -NoProfile -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -Uri '%source%' -OutFile '%target%'" && exit /b 0
exit /b 1

:unpack archive dest
rem System32's bsdtar by absolute path (a git-bash PATH cannot shadow it, and its GNU tar
rem neither reads zips nor takes drive-letter paths); PowerShell's Expand-Archive as the
rem fallback.
if not exist "%~2" mkdir "%~2"
if exist "%SystemRoot%\System32\tar.exe" (
	"%SystemRoot%\System32\tar.exe" -xf "%~1" -C "%~2" && exit /b 0
)
powershell -NoProfile -Command "Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::ExtractToDirectory('%~1', '%~2')" && exit /b 0
exit /b 1
