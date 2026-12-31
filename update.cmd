@echo off
rem In-place update for an existing installation: download the latest release zip from GitHub
rem and merge it over this folder. The zip holds no pob\, so the PoB you installed (and any
rem builds you saved) stay untouched. Uses only what Windows 10+ ships (PowerShell resolves,
rem System32's tar unpacks, curl downloads, robocopy merges). The file is kept pure
rem ASCII on purpose: cmd reads batch files in the console codepage, and UTF-8 Chinese in here
rem would garble (a stray lead byte swallows the newline and rem text turns into commands).
rem   this script               update from the latest GitHub release
rem   this script <zip path>    update from a release zip downloaded by hand
rem First install? Double-click the installer script instead.
setlocal
set "HERE=%~dp0"
if not exist "%HERE%pob\Launch.lua" (
	echo pob\ is missing here: this is not an installed folder, or PoB was never set up.
	echo First install: double-click the installer script in the folder you unzipped.
	pause
	exit /b 1
)
set "DOWNLOADED="
set "ZIP="
set "URL="
if not "%~1"=="" set "ZIP=%~1"
if "%~1"=="" set "DOWNLOADED=1"
if "%~1"=="" set "ZIP=%TEMP%\pob-zh-update.zip"
if defined DOWNLOADED echo Resolving the latest release ...
if defined DOWNLOADED for /f "delims=" %%u in ('powershell -NoProfile -Command "$r = Invoke-RestMethod 'https://api.github.com/repos/Vecol/Pob-poe2-zh-overlay/releases/latest'; $a = $r.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1; if ($a) { $a.browser_download_url }"') do set "URL=%%u"
if defined DOWNLOADED if not defined URL (
	echo Could not resolve the latest release. Download the zip by hand from
	echo   https://github.com/Vecol/Pob-poe2-zh-overlay/releases
	echo and run this script again with the zip's path as the argument.
	pause
	exit /b 1
)
if defined DOWNLOADED echo Downloading the update ...
if defined DOWNLOADED call :download "%URL%" "%ZIP%" || goto :fail
echo Unpacking the new release ...
set "STAGE=%TEMP%\pob-zh-new"
rd /s /q "%STAGE%" 2>nul
call :unpack "%ZIP%" "%STAGE%"
echo Merging over this folder (pob\ and this script stay as they are) ...
rem %HERE% ends in a backslash; the dot keeps it out of the closing quote, where it would
rem escape it and robocopy would fail on the mangled argument. The running script is excluded
rem by its bare name — a full-path /XF pattern does not match robocopy's source names, and
rem overwriting this very file mid-run shifts cmd's read offset into mid-line garbage.
robocopy "%STAGE%" "%HERE%." /E /NJH /NJS /NFL /NDL /XF update.cmd >nul
if errorlevel 8 goto :fail
rd /s /q "%STAGE%" 2>nul
if defined DOWNLOADED del "%ZIP%" 2>nul
echo Updated. Double-click LaunchZh.cmd to play.
exit /b 0
:fail
echo Download, unpack or merge failed: is "%ZIP%" a release zip? Nothing was changed in this folder.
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
rem System32's bsdtar by absolute path: it reads zip archives and the UTF-8 flag on Chinese file
rem names, handles drive-letter paths, and a git-bash PATH cannot shadow it. PowerShell's
rem Expand-Archive as the fallback, which garbles such names — tolerable, for a fallback that
rem should be rare.
if not exist "%~2" mkdir "%~2"
if exist "%SystemRoot%\System32\tar.exe" (
	"%SystemRoot%\System32\tar.exe" -xf "%~1" -C "%~2" && exit /b 0
)
powershell -NoProfile -Command "Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::ExtractToDirectory('%~1', '%~2')" && exit /b 0
exit /b 1
