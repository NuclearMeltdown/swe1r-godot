@echo off
rem Sets up swe1r-godot from console: Godot engine, WebRTC extension, Python helpers, and local
rem asset conversion from your Steam or GOG copy of STAR WARS Episode I Racer (PC).
setlocal
set "ROOT=%~dp0"
set "GODOT=Godot_v4.7.2-stable_win64"
set "GODOT_URL=https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/%GODOT%.exe.zip"

if not exist "%ROOT%engine\%GODOT%.exe" (
	echo Downloading Godot 4.7.2 ...
	if not exist "%ROOT%engine" mkdir "%ROOT%engine"
	type nul > "%ROOT%engine\._sc_"
	curl -fL -o "%ROOT%engine\godot.zip" "%GODOT_URL%" || goto :fail
	tar -xf "%ROOT%engine\godot.zip" -C "%ROOT%engine" || goto :fail
	del "%ROOT%engine\godot.zip"
)

if not exist "%ROOT%tools\venv\Scripts\python.exe" (
	echo Setting up Python ...
	py -3 -m venv "%ROOT%tools\venv" 2>nul || python -m venv "%ROOT%tools\venv" || goto :nopython
	"%ROOT%tools\venv\Scripts\python" -m pip install -q -r "%ROOT%tools\requirements.txt" || goto :fail
)

if not exist "%ROOT%game\addons\webrtc_native\lib\libwebrtc_native.windows.template_release.x86_64.dll" (
	echo Preparing WebRTC multiplayer runtime ...
	"%ROOT%tools\venv\Scripts\python" -I "%ROOT%tools\bootstrap.py" --webrtc || goto :fail
)

set "GAME=%~1"
if "%GAME%"=="" set /p "GAME=Folder of STAR WARS Episode I Racer (Steam or GOG): "
if not defined GAME goto :fail
set "GAME=%GAME:"=%"
cd /d "%ROOT%tools"
venv\Scripts\python -I setup_data.py "%GAME%" < nul || goto :fail
echo Preparing Godot project cache ...
if exist "%ROOT%engine\%GODOT%_console.exe" (
	"%ROOT%engine\%GODOT%_console.exe" --headless --path "%ROOT%game" --import || goto :fail
) else (
	"%ROOT%engine\%GODOT%.exe" --headless --path "%ROOT%game" --import || goto :fail
)
if not exist "%ROOT%game\.godot\global_script_class_cache.cfg" goto :fail
"%ROOT%tools\venv\Scripts\python" -I "%ROOT%tools\import_saves.py" import "%GAME%" >nul 2>nul
echo.
echo Done. Play.bat or Launcher.bat starts the game.
pause
exit /b 0

:nopython
echo Python 3 is missing: https://www.python.org/downloads/
:fail
echo Setup aborted.
pause
exit /b 1
