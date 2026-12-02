/* SWE1R-Godot Windows single-executable GUI Launcher & Play wrapper (GNU GPL-3.0). */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <wchar.h>

#define GODOT_BASE L"Godot_v4.7.2-stable_win64"
#define WEBRTC_DLL L"game\\addons\\webrtc_native\\lib\\libwebrtc_native.windows.template_release.x86_64.dll"
#define CMD_CAP 32768

static int file_exists(const wchar_t *path) {
	DWORD attr = GetFileAttributesW(path);
	return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

static void show_error(const wchar_t *msg) {
	MessageBoxW(NULL, msg, L"SWE1R-Godot", MB_OK | MB_ICONERROR);
}

static void join_path(wchar_t *dst, size_t cap, const wchar_t *base, const wchar_t *rel) {
	_snwprintf_s(dst, cap, _TRUNCATE, L"%ls\\%ls", base, rel);
}

static void ensure_portable_marker(const wchar_t *root) {
	wchar_t eng_dir[MAX_PATH];
	wchar_t sc_file[MAX_PATH];
	join_path(eng_dir, MAX_PATH, root, L"engine");
	CreateDirectoryW(eng_dir, NULL);
	join_path(sc_file, MAX_PATH, eng_dir, L"._sc_");
	if (!file_exists(sc_file)) {
		HANDLE h = CreateFileW(sc_file, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
		if (h != INVALID_HANDLE_VALUE) {
			CloseHandle(h);
		}
	}
}

static int append_raw(wchar_t *buf, size_t cap, size_t *pos, const wchar_t *text) {
	size_t n = wcslen(text);
	if (*pos + n >= cap) {
		return 0;
	}
	wmemcpy(buf + *pos, text, n);
	*pos += n;
	buf[*pos] = L'\0';
	return 1;
}

static int append_quoted(wchar_t *buf, size_t cap, size_t *pos, const wchar_t *arg) {
	int need_quotes = (*arg == L'\0');
	const wchar_t *p;
	for (p = arg; *p; ++p) {
		if (*p == L' ' || *p == L'\t' || *p == L'"') {
			need_quotes = 1;
			break;
		}
	}
	if (!need_quotes) {
		return append_raw(buf, cap, pos, arg);
	}
	if (!append_raw(buf, cap, pos, L"\"")) {
		return 0;
	}
	for (p = arg; *p; ++p) {
		size_t bs = 0;
		while (*p == L'\\') {
			++bs;
			++p;
		}
		if (*p == L'\0') {
			for (size_t i = 0; i < bs * 2; ++i) {
				if (!append_raw(buf, cap, pos, L"\\")) return 0;
			}
			break;
		}
		if (*p == L'"') {
			for (size_t i = 0; i < bs * 2 + 1; ++i) {
				if (!append_raw(buf, cap, pos, L"\\")) return 0;
			}
			if (!append_raw(buf, cap, pos, L"\"")) return 0;
		} else {
			wchar_t ch[2] = { *p, L'\0' };
			for (size_t i = 0; i < bs; ++i) {
				if (!append_raw(buf, cap, pos, L"\\")) return 0;
			}
			if (!append_raw(buf, cap, pos, ch)) return 0;
		}
	}
	return append_raw(buf, cap, pos, L"\"");
}

static int run_wait(wchar_t *cmdline, const wchar_t *cwd, DWORD flags, DWORD *out_code) {
	STARTUPINFOW si;
	PROCESS_INFORMATION pi;
	ZeroMemory(&si, sizeof(si));
	ZeroMemory(&pi, sizeof(pi));
	si.cb = sizeof(si);
	if (!CreateProcessW(NULL, cmdline, NULL, NULL, FALSE, flags, NULL, cwd, &si, &pi)) {
		return 0;
	}
	WaitForSingleObject(pi.hProcess, INFINITE);
	if (out_code) {
		GetExitCodeProcess(pi.hProcess, out_code);
	}
	CloseHandle(pi.hThread);
	CloseHandle(pi.hProcess);
	return 1;
}

static int launch_detached(wchar_t *cmdline, const wchar_t *cwd) {
	STARTUPINFOW si;
	PROCESS_INFORMATION pi;
	ZeroMemory(&si, sizeof(si));
	ZeroMemory(&pi, sizeof(pi));
	si.cb = sizeof(si);
	if (!CreateProcessW(NULL, cmdline, NULL, NULL, FALSE, 0, NULL, cwd, &si, &pi)) {
		return 0;
	}
	CloseHandle(pi.hThread);
	CloseHandle(pi.hProcess);
	return 1;
}

static void open_setup_console(void) {
	if (AllocConsole()) {
		FILE *f = NULL;
		_wfreopen_s(&f, L"CONIN$", L"r", stdin);
		_wfreopen_s(&f, L"CONOUT$", L"w", stdout);
		_wfreopen_s(&f, L"CONOUT$", L"w", stderr);
		SetConsoleTitleW(L"SWE1R-Godot - First-Time Setup");
	}
}

static int bootstrap_runtime(const wchar_t *root, const wchar_t *python_exe, int need_venv, int need_webrtc) {
	wchar_t *cmd = (wchar_t *)calloc(CMD_CAP, sizeof(wchar_t));
	wchar_t venv_dir[MAX_PATH];
	wchar_t req_file[MAX_PATH];
	wchar_t bootstrap_py[MAX_PATH];
	DWORD rc = 1;
	if (!cmd) {
		show_error(L"Out of memory during runtime setup.");
		return 0;
	}
	join_path(venv_dir, MAX_PATH, root, L"tools\\venv");
	join_path(req_file, MAX_PATH, root, L"tools\\requirements.txt");
	join_path(bootstrap_py, MAX_PATH, root, L"tools\\bootstrap.py");

	open_setup_console();

	if (need_venv) {
		size_t pos = 0;
		wprintf(L"Setting up isolated local Python environment...\n");
		append_raw(cmd, CMD_CAP, &pos, L"py -3 -m venv ");
		append_quoted(cmd, CMD_CAP, &pos, venv_dir);
		if (!run_wait(cmd, root, 0, &rc) || rc != 0 || !file_exists(python_exe)) {
			pos = 0;
			cmd[0] = L'\0';
			append_raw(cmd, CMD_CAP, &pos, L"python -m venv ");
			append_quoted(cmd, CMD_CAP, &pos, venv_dir);
			if (!run_wait(cmd, root, 0, &rc) || rc != 0 || !file_exists(python_exe)) {
				FreeConsole();
				free(cmd);
				show_error(
					L"Python 3 was not found on PATH.\n\n"
					L"Please install Python 3 from https://www.python.org/downloads/ "
					L"(enable \"Add python.exe to PATH\") and run SWE1R-Godot.exe again.");
				return 0;
			}
		}
		wprintf(L"Installing required Python package (pefile)...\n");
		pos = 0;
		cmd[0] = L'\0';
		append_quoted(cmd, CMD_CAP, &pos, python_exe);
		append_raw(cmd, CMD_CAP, &pos, L" -m pip install --disable-pip-version-check -q -r ");
		append_quoted(cmd, CMD_CAP, &pos, req_file);
		if (!run_wait(cmd, root, 0, &rc) || rc != 0) {
			FreeConsole();
			free(cmd);
			show_error(L"Failed to install required Python dependencies (pefile).\nCheck your internet connection and retry.");
			return 0;
		}
	}

	if (need_webrtc && file_exists(bootstrap_py)) {
		size_t pos = 0;
		cmd[0] = L'\0';
		wprintf(L"Preparing WebRTC multiplayer runtime...\n");
		append_quoted(cmd, CMD_CAP, &pos, python_exe);
		append_raw(cmd, CMD_CAP, &pos, L" -I ");
		append_quoted(cmd, CMD_CAP, &pos, bootstrap_py);
		append_raw(cmd, CMD_CAP, &pos, L" --webrtc");
		if (!run_wait(cmd, root, 0, &rc) || rc != 0) {
			FreeConsole();
			free(cmd);
			show_error(L"Failed to download WebRTC multiplayer runtime.\nCheck your internet connection and retry.");
			return 0;
		}
	}

	FreeConsole();
	free(cmd);
	return 1;
}

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE hPrev, LPWSTR lpCmdLine, int nCmdShow) {
	(void)hInst;
	(void)hPrev;
	(void)lpCmdLine;
	(void)nCmdShow;

	wchar_t root[MAX_PATH];
	DWORD len = GetModuleFileNameW(NULL, root, MAX_PATH);
	if (len == 0 || len >= MAX_PATH) {
		show_error(L"Failed to determine launcher path.");
		return 1;
	}
	wchar_t *slash = wcsrchr(root, L'\\');
	if (slash) {
		*slash = L'\0';
	}

	int argc = 0;
	LPWSTR *argv = CommandLineToArgvW(GetCommandLineW(), &argc);
	int want_play = 0;
	for (int i = 1; i < argc; ++i) {
		if (_wcsicmp(argv[i], L"--play") == 0) {
			want_play = 1;
			break;
		}
	}

	ensure_portable_marker(root);

	wchar_t godot_gui[MAX_PATH];
	wchar_t godot_con[MAX_PATH];
	wchar_t setup_json[MAX_PATH];
	wchar_t game_dir[MAX_PATH];
	join_path(godot_gui, MAX_PATH, root, L"engine\\" GODOT_BASE L".exe");
	join_path(godot_con, MAX_PATH, root, L"engine\\" GODOT_BASE L"_console.exe");
	join_path(setup_json, MAX_PATH, root, L"game\\data\\setup.json");
	join_path(game_dir, MAX_PATH, root, L"game");

	if (!file_exists(godot_gui)) {
		if (argv) LocalFree(argv);
		show_error(L"Portable Godot engine not found at engine\\" GODOT_BASE L".exe.\nPlease re-extract the release archive.");
		return 1;
	}

	wchar_t *cmd = (wchar_t *)calloc(CMD_CAP, sizeof(wchar_t));
	if (!cmd) {
		if (argv) LocalFree(argv);
		show_error(L"Out of memory.");
		return 1;
	}

	if (want_play && file_exists(setup_json)) {
		wchar_t cache_cfg[MAX_PATH];
		join_path(cache_cfg, MAX_PATH, root, L"game\\.godot\\global_script_class_cache.cfg");
		if (!file_exists(cache_cfg)) {
			const wchar_t *importer = file_exists(godot_con) ? godot_con : godot_gui;
			size_t ipos = 0;
			DWORD irc = 0;
			append_quoted(cmd, CMD_CAP, &ipos, importer);
			append_raw(cmd, CMD_CAP, &ipos, L" --headless --path ");
			append_quoted(cmd, CMD_CAP, &ipos, game_dir);
			append_raw(cmd, CMD_CAP, &ipos, L" --import");
			run_wait(cmd, root, CREATE_NO_WINDOW, &irc);
			cmd[0] = L'\0';
		}
		size_t pos = 0;
		append_quoted(cmd, CMD_CAP, &pos, godot_gui);
		append_raw(cmd, CMD_CAP, &pos, L" --path ");
		append_quoted(cmd, CMD_CAP, &pos, game_dir);
		for (int i = 1; i < argc; ++i) {
			if (_wcsicmp(argv[i], L"--play") == 0) {
				continue;
			}
			append_raw(cmd, CMD_CAP, &pos, L" ");
			append_quoted(cmd, CMD_CAP, &pos, argv[i]);
		}
		int ok = launch_detached(cmd, root);
		free(cmd);
		if (argv) LocalFree(argv);
		if (!ok) {
			show_error(L"Failed to start SWE1R-Godot.");
			return 1;
		}
		return 0;
	}

	wchar_t python_exe[MAX_PATH];
	wchar_t webrtc_dll[MAX_PATH];
	wchar_t patcher_dir[MAX_PATH];
	join_path(python_exe, MAX_PATH, root, L"tools\\venv\\Scripts\\python.exe");
	join_path(webrtc_dll, MAX_PATH, root, WEBRTC_DLL);
	join_path(patcher_dir, MAX_PATH, root, L"patcher");

	int need_venv = !file_exists(python_exe);
	int need_webrtc = !file_exists(webrtc_dll);
	if (need_venv || need_webrtc) {
		if (!bootstrap_runtime(root, python_exe, need_venv, need_webrtc)) {
			free(cmd);
			if (argv) LocalFree(argv);
			return 1;
		}
	}

	size_t pos = 0;
	append_quoted(cmd, CMD_CAP, &pos, godot_gui);
	append_raw(cmd, CMD_CAP, &pos, L" --path ");
	append_quoted(cmd, CMD_CAP, &pos, patcher_dir);
	append_raw(cmd, CMD_CAP, &pos, L" -- --python=");
	append_quoted(cmd, CMD_CAP, &pos, python_exe);
	for (int i = 1; i < argc; ++i) {
		if (_wcsicmp(argv[i], L"--play") == 0) {
			continue;
		}
		append_raw(cmd, CMD_CAP, &pos, L" ");
		append_quoted(cmd, CMD_CAP, &pos, argv[i]);
	}

	int ok = launch_detached(cmd, root);
	free(cmd);
	if (argv) LocalFree(argv);
	if (!ok) {
		show_error(L"Failed to launch SWE1R-Godot GUI Launcher.");
		return 1;
	}
	return 0;
}
