@echo off
rem Starts the game with the bundled Godot engine. All paths are relative to this folder.
if not exist "%~dp0game\.godot\global_script_class_cache.cfg" (
	if exist "%~dp0engine\Godot_v4.7.2-stable_win64_console.exe" (
		"%~dp0engine\Godot_v4.7.2-stable_win64_console.exe" --headless --path "%~dp0game" --import
	) else (
		"%~dp0engine\Godot_v4.7.2-stable_win64.exe" --headless --path "%~dp0game" --import
	)
)
start "" "%~dp0engine\Godot_v4.7.2-stable_win64.exe" --path "%~dp0game" %*
