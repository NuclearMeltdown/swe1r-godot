@echo off
rem Launches the SWE1R-Godot GUI Launcher & Patcher. All paths are relative to this folder.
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
) else (
	if not exist "%ROOT%engine\._sc_" type nul > "%ROOT%engine\._sc_"
)

set "PYTHON=%ROOT%tools\venv\Scripts\python.exe"
if not exist "%PYTHON%" (
	echo Setting up local Python environment ...
	py -3 -m venv "%ROOT%tools\venv" 2>nul || python -m venv "%ROOT%tools\venv" || goto :nopython
	"%PYTHON%" -m pip install -q -r "%ROOT%tools\requirements.txt" || goto :fail
)

if not exist "%ROOT%game\addons\webrtc_native\lib\libwebrtc_native.windows.template_release.x86_64.dll" (
	echo Preparing WebRTC multiplayer runtime ...
	"%PYTHON%" -I "%ROOT%tools\bootstrap.py" --webrtc || goto :fail
)

start "" "%ROOT%engine\%GODOT%.exe" --path "%ROOT%patcher" -- --python="%PYTHON%" %*
exit /b 0

:nopython
echo Python 3 is missing: https://www.python.org/downloads/
:fail
echo Launcher startup aborted.
pause
exit /b 1
