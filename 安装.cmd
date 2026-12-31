@echo off
rem First install for players: download the latest PoB Community portable build into pob\ and
rem unpack it there. Uses only what Windows 10+ ships (curl and PowerShell); no Python, no game install
rem needed on this machine. Afterwards PoB keeps itself up to date. If the download fails, fetch
rem the Portable zip by hand from the releases page and unpack it into pob\ yourself.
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
curl -L --retry 3 --retry-delay 3 -o "%ZIP%" "%URL%" || goto :fail
echo Unpacking into pob\ ...
"%SystemRoot%\System32\tar.exe" -xf "%ZIP%" -C "%POB%" || goto :fail
del "%ZIP%" 2>nul
echo Done. Double-click LaunchZh.cmd to start Path of Building in Chinese.
pause
exit /b 0
:fail
echo Download or unpack failed. Download the Portable zip by hand from
echo   %URL%
echo and unpack it into %POB%, then double-click LaunchZh.cmd.
pause
exit /b 1
