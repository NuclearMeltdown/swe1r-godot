/* SWE1R-Godot Windows single-executable GUI Launcher & Play wrapper (GNU GPL-3.0). */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <wchar.h>

#define GODOT_BASE L"Godot_v4.7.2-stable_win64"
#define RUNTIME_EXE L"engine\\SWE1R-Godot-Runtime.exe"
#define WEBRTC_DLL L"game\\addons\\webrtc_native\\lib\\libwebrtc_native.windows.template_release.x86_64.dll"
#define WEBRTC_DLL_ENGINE L"engine\\libwebrtc_native.windows.template_release.x86_64.dll"
#define PATH_CAP 1024
#define CMD_CAP 32768

static int file_exists(const wchar_t *path) {
	DWORD attr = GetFileAttributesW(path);
	return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

static void clear_readonly_attr(const wchar_t *path) {
	DWORD attr = GetFileAttributesW(path);
	if (attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_READONLY)) {
		SetFileAttributesW(path, attr & ~FILE_ATTRIBUTE_READONLY);
	}
}

static int same_runtime_binary(const wchar_t *runtime_exe, const wchar_t *alias_exe) {
	HANDLE ha = CreateFileW(runtime_exe, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
	if (ha == INVALID_HANDLE_VALUE) {
		return 0;
	}
	HANDLE hb = CreateFileW(alias_exe, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
	if (hb == INVALID_HANDLE_VALUE) {
		CloseHandle(ha);
		return 0;
	}
	BY_HANDLE_FILE_INFORMATION ia;
	BY_HANDLE_FILE_INFORMATION ib;
	ZeroMemory(&ia, sizeof(ia));
	ZeroMemory(&ib, sizeof(ib));
	int same = 0;
	if (GetFileInformationByHandle(ha, &ia) && GetFileInformationByHandle(hb, &ib)) {
		int same_size = (ia.nFileSizeHigh == ib.nFileSizeHigh &&
						 ia.nFileSizeLow == ib.nFileSizeLow &&
						 (ia.nFileSizeHigh != 0 || ia.nFileSizeLow != 0));
		int same_index = (same_size &&
						  ia.dwVolumeSerialNumber == ib.dwVolumeSerialNumber &&
						  ia.nFileIndexHigh == ib.nFileIndexHigh &&
						  ia.nFileIndexLow == ib.nFileIndexLow &&
						  (ia.nFileIndexHigh != 0 || ia.nFileIndexLow != 0));
		int same_mtime = (same_size &&
						  ia.ftLastWriteTime.dwHighDateTime == ib.ftLastWriteTime.dwHighDateTime &&
						  ia.ftLastWriteTime.dwLowDateTime == ib.ftLastWriteTime.dwLowDateTime &&
						  (ia.ftLastWriteTime.dwHighDateTime != 0 || ia.ftLastWriteTime.dwLowDateTime != 0));
		same = (same_index || same_mtime);
	}
	CloseHandle(ha);
	CloseHandle(hb);
	return same;
}

static void split_dir_name(const wchar_t *path, wchar_t *dir, size_t dir_cap, const wchar_t **name_out) {
	const wchar_t *slash = wcsrchr(path, L'\\');
	if (slash) {
		size_t n = (size_t)(slash - path);
		if (n >= dir_cap) {
			n = dir_cap - 1;
		}
		wmemcpy(dir, path, n);
		dir[n] = L'\0';
		*name_out = slash + 1;
	} else {
		dir[0] = L'.';
		dir[1] = L'\0';
		*name_out = path;
	}
}

static void cleanup_stale_old_aliases(const wchar_t *alias_exe) {
	wchar_t dir[PATH_CAP];
	wchar_t pattern[PATH_CAP];
	wchar_t victim[PATH_CAP];
	const wchar_t *name = NULL;
	split_dir_name(alias_exe, dir, PATH_CAP, &name);
	_snwprintf_s(pattern, PATH_CAP, _TRUNCATE, L"%ls\\.%ls.old*", dir, name);
	WIN32_FIND_DATAW fd;
	HANDLE h = FindFirstFileW(pattern, &fd);
	if (h == INVALID_HANDLE_VALUE) {
		return;
	}
	do {
		if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
			continue;
		}
		_snwprintf_s(victim, PATH_CAP, _TRUNCATE, L"%ls\\%ls", dir, fd.cFileName);
		clear_readonly_attr(victim);
		DeleteFileW(victim);
	} while (FindNextFileW(h, &fd));
	FindClose(h);
}

static int retire_stale_alias(const wchar_t *alias_exe, int attempt, DWORD *out_err) {
	wchar_t dir[PATH_CAP];
	wchar_t old_path[PATH_CAP];
	const wchar_t *name = NULL;
	split_dir_name(alias_exe, dir, PATH_CAP, &name);
	clear_readonly_attr(alias_exe);

	_snwprintf_s(old_path, PATH_CAP, _TRUNCATE, L"%ls\\.%ls.old", dir, name);
	clear_readonly_attr(old_path);
	if (MoveFileExW(alias_exe, old_path, MOVEFILE_REPLACE_EXISTING)) {
		DeleteFileW(old_path);
		return 1;
	}

	_snwprintf_s(old_path, PATH_CAP, _TRUNCATE, L"%ls\\.%ls.old-%lu-%d", dir, name, (unsigned long)GetCurrentProcessId(), attempt);
	clear_readonly_attr(old_path);
	if (MoveFileExW(alias_exe, old_path, MOVEFILE_REPLACE_EXISTING)) {
		DeleteFileW(old_path);
		return 1;
	}

	if (DeleteFileW(alias_exe)) {
		return 1;
	}
	DWORD err = GetLastError();
	if (err == ERROR_FILE_NOT_FOUND || !file_exists(alias_exe)) {
		return 1;
	}
	if (out_err) {
		*out_err = err;
	}
	return 0;
}

static int atomic_copy_runtime(const wchar_t *runtime_exe, const wchar_t *alias_exe, int attempt, DWORD *out_err) {
	wchar_t dir[PATH_CAP];
	wchar_t tmp_path[PATH_CAP];
	const wchar_t *name = NULL;
	split_dir_name(alias_exe, dir, PATH_CAP, &name);
	_snwprintf_s(tmp_path, PATH_CAP, _TRUNCATE, L"%ls\\.%ls.tmp-%lu-%d", dir, name, (unsigned long)GetCurrentProcessId(), attempt);

	if (!CopyFileW(runtime_exe, tmp_path, FALSE)) {
		DWORD err = GetLastError();
		DeleteFileW(tmp_path);
		if (out_err) {
			*out_err = err;
		}
		return 0;
	}
	if (same_runtime_binary(runtime_exe, alias_exe)) {
		DeleteFileW(tmp_path);
		return 1;
	}
	clear_readonly_attr(alias_exe);
	if (MoveFileExW(tmp_path, alias_exe, MOVEFILE_REPLACE_EXISTING)) {
		return 1;
	}
	DWORD err = GetLastError();
	DeleteFileW(tmp_path);
	if (same_runtime_binary(runtime_exe, alias_exe)) {
		return 1;
	}
	if (out_err) {
		*out_err = err;
	}
	return 0;
}

static int ensure_runtime_link(const wchar_t *runtime_exe, const wchar_t *alias_exe, DWORD *out_err) {
	DWORD last_err = ERROR_SUCCESS;
	if (out_err) {
		*out_err = ERROR_SUCCESS;
	}
	if (!file_exists(runtime_exe)) {
		last_err = GetLastError();
		if (last_err == ERROR_SUCCESS) {
			last_err = ERROR_FILE_NOT_FOUND;
		}
		if (out_err) {
			*out_err = last_err;
		}
		return 0;
	}

	cleanup_stale_old_aliases(alias_exe);

	if (same_runtime_binary(runtime_exe, alias_exe)) {
		return 1;
	}

	int hardlink_unsupported = 0;
	for (int attempt = 0; attempt < 20; ++attempt) {
		if (same_runtime_binary(runtime_exe, alias_exe)) {
			return 1;
		}
		if (file_exists(alias_exe)) {
			if (!retire_stale_alias(alias_exe, attempt, &last_err)) {
				if (same_runtime_binary(runtime_exe, alias_exe)) {
					return 1;
				}
				Sleep(100);
				continue;
			}
		}
		if (!hardlink_unsupported) {
			if (CreateHardLinkW(alias_exe, runtime_exe, NULL)) {
				return 1;
			}
			last_err = GetLastError();
			if (same_runtime_binary(runtime_exe, alias_exe)) {
				return 1;
			}
			if (last_err == ERROR_INVALID_FUNCTION ||
				last_err == ERROR_NOT_SUPPORTED ||
				last_err == ERROR_NOT_SAME_DEVICE ||
				last_err == ERROR_TOO_MANY_LINKS) {
				hardlink_unsupported = 1;
			}
		}
		if (atomic_copy_runtime(runtime_exe, alias_exe, attempt, &last_err)) {
			return 1;
		}
		if (same_runtime_binary(runtime_exe, alias_exe)) {
			return 1;
		}
		if (last_err != ERROR_SHARING_VIOLATION &&
			last_err != ERROR_LOCK_VIOLATION &&
			last_err != ERROR_ACCESS_DENIED &&
			last_err != ERROR_ALREADY_EXISTS &&
			last_err != ERROR_FILE_EXISTS) {
			break;
		}
		Sleep(100);
	}

	if (out_err) {
		*out_err = last_err;
	}
	return 0;
}

static void show_error(const wchar_t *msg) {
	MessageBoxW(NULL, msg, L"SWE1R-Godot", MB_OK | MB_ICONERROR);
}

static void show_link_error(const wchar_t *rel_alias, DWORD err) {
	wchar_t msg[512];
	_snwprintf_s(
		msg,
		512,
		_TRUNCATE,
		L"Failed to prepare %ls runtime link (Win32 error %lu).\n\nCheck folder write permissions or antivirus restrictions.",
		rel_alias,
		(unsigned long)err);
	show_error(msg);
}

static void join_path(wchar_t *dst, size_t cap, const wchar_t *base, const wchar_t *rel) {
	_snwprintf_s(dst, cap, _TRUNCATE, L"%ls\\%ls", base, rel);
}

static void ensure_portable_marker(const wchar_t *root) {
	wchar_t eng_dir[PATH_CAP];
	wchar_t sc_file[PATH_CAP];
	join_path(eng_dir, PATH_CAP, root, L"engine");
	CreateDirectoryW(eng_dir, NULL);
	join_path(sc_file, PATH_CAP, eng_dir, L"._sc_");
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
	wchar_t venv_dir[PATH_CAP];
	wchar_t req_file[PATH_CAP];
	wchar_t bootstrap_py[PATH_CAP];
	DWORD rc = 1;
	if (!cmd) {
		show_error(L"Out of memory during runtime setup.");
		return 0;
	}
	join_path(venv_dir, PATH_CAP, root, L"tools\\venv");
	join_path(req_file, PATH_CAP, root, L"tools\\requirements.txt");
	join_path(bootstrap_py, PATH_CAP, root, L"tools\\bootstrap.py");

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

	wchar_t root[PATH_CAP];
	DWORD len = GetModuleFileNameW(NULL, root, PATH_CAP);
	if (len == 0 || len >= PATH_CAP) {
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

	wchar_t godot_gui[PATH_CAP];
	wchar_t godot_con[PATH_CAP];
	wchar_t runtime_exe[PATH_CAP];
	wchar_t game_pck[PATH_CAP];
	wchar_t patcher_pck[PATH_CAP];
	wchar_t game_exe[PATH_CAP];
	wchar_t patcher_exe[PATH_CAP];
	wchar_t setup_json[PATH_CAP];
	wchar_t game_dir[PATH_CAP];
	wchar_t data_dir[PATH_CAP];
	wchar_t webrtc_dll[PATH_CAP];
	wchar_t webrtc_engine[PATH_CAP];
	join_path(godot_gui, PATH_CAP, root, L"engine\\" GODOT_BASE L".exe");
	join_path(godot_con, PATH_CAP, root, L"engine\\" GODOT_BASE L"_console.exe");
	join_path(runtime_exe, PATH_CAP, root, RUNTIME_EXE);
	join_path(game_pck, PATH_CAP, root, L"engine\\game.pck");
	join_path(patcher_pck, PATH_CAP, root, L"engine\\patcher.pck");
	join_path(game_exe, PATH_CAP, root, L"engine\\game.exe");
	join_path(patcher_exe, PATH_CAP, root, L"engine\\patcher.exe");
	join_path(setup_json, PATH_CAP, root, L"game\\data\\setup.json");
	join_path(game_dir, PATH_CAP, root, L"game");
	join_path(data_dir, PATH_CAP, root, L"game\\data");
	join_path(webrtc_dll, PATH_CAP, root, WEBRTC_DLL);
	join_path(webrtc_engine, PATH_CAP, root, WEBRTC_DLL_ENGINE);

	if (!file_exists(webrtc_engine) && file_exists(webrtc_dll)) {
		CopyFileW(webrtc_dll, webrtc_engine, FALSE);
	}

	int use_pck_game = file_exists(runtime_exe) && file_exists(game_pck);
	int use_pck_patcher = file_exists(runtime_exe) && file_exists(patcher_pck);
	if (!file_exists(runtime_exe) && !file_exists(godot_gui)) {
		if (argv) LocalFree(argv);
		show_error(L"Portable Godot runtime not found at engine\\SWE1R-Godot-Runtime.exe.\nPlease re-extract the release archive.");
		return 1;
	}

	wchar_t *cmd = (wchar_t *)calloc(CMD_CAP, sizeof(wchar_t));
	if (!cmd) {
		if (argv) LocalFree(argv);
		show_error(L"Out of memory.");
		return 1;
	}

	if (want_play && file_exists(setup_json)) {
		size_t pos = 0;
		if (use_pck_game) {
			DWORD link_err = ERROR_SUCCESS;
			if (!ensure_runtime_link(runtime_exe, game_exe, &link_err)) {
				free(cmd);
				if (argv) LocalFree(argv);
				show_link_error(L"engine\\game.exe", link_err);
				return 1;
			}
			append_quoted(cmd, CMD_CAP, &pos, game_exe);
			append_raw(cmd, CMD_CAP, &pos, L" -- --data-dir=");
			append_quoted(cmd, CMD_CAP, &pos, data_dir);
		} else {
			wchar_t cache_cfg[PATH_CAP];
			join_path(cache_cfg, PATH_CAP, root, L"game\\.godot\\global_script_class_cache.cfg");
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
			append_quoted(cmd, CMD_CAP, &pos, godot_gui);
			append_raw(cmd, CMD_CAP, &pos, L" --path ");
			append_quoted(cmd, CMD_CAP, &pos, game_dir);
		}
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

	wchar_t python_exe[PATH_CAP];
	wchar_t patcher_dir[PATH_CAP];
	join_path(python_exe, PATH_CAP, root, L"tools\\venv\\Scripts\\python.exe");
	join_path(patcher_dir, PATH_CAP, root, L"patcher");

	int need_venv = !file_exists(python_exe);
	int need_webrtc = !file_exists(webrtc_engine) && !file_exists(webrtc_dll);
	if (need_venv || need_webrtc) {
		if (!bootstrap_runtime(root, python_exe, need_venv, need_webrtc)) {
			free(cmd);
			if (argv) LocalFree(argv);
			return 1;
		}
	}

	size_t pos = 0;
	if (use_pck_patcher) {
		DWORD link_err = ERROR_SUCCESS;
		if (!ensure_runtime_link(runtime_exe, patcher_exe, &link_err)) {
			free(cmd);
			if (argv) LocalFree(argv);
			show_link_error(L"engine\\patcher.exe", link_err);
			return 1;
		}
		append_quoted(cmd, CMD_CAP, &pos, patcher_exe);
		append_raw(cmd, CMD_CAP, &pos, L" -- --root=");
		append_quoted(cmd, CMD_CAP, &pos, root);
		append_raw(cmd, CMD_CAP, &pos, L" --python=");
		append_quoted(cmd, CMD_CAP, &pos, python_exe);
	} else {
		append_quoted(cmd, CMD_CAP, &pos, godot_gui);
		append_raw(cmd, CMD_CAP, &pos, L" --path ");
		append_quoted(cmd, CMD_CAP, &pos, patcher_dir);
		append_raw(cmd, CMD_CAP, &pos, L" -- --python=");
		append_quoted(cmd, CMD_CAP, &pos, python_exe);
	}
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
