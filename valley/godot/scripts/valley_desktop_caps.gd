extends RefCounted
class_name ValleyDesktopCaps
## Desktop capabilities requested by MaiBot's desktop-pet protocol, ported from MaiBot.Godot's
## GodotScreenCapture and RunningApplications.
##   - capture_primary_screen(): one PNG frame of the primary screen, RGB8, longest edge <= 1920,
##     1 B .. 16 MiB.
##   - read_running_applications(): process names of running applications, plus main-window titles
##     on Windows.
## Every entry point returns a plain Dictionary with `ok` so callers can forward `error` straight
## into a protocol ack. The `*_ack()` helpers return the exact ack payload shape the protocol uses.

const MAX_SCREEN_EDGE: int = 1920
const MAX_PNG_BYTES: int = 16 * 1024 * 1024
const MAX_APPLICATIONS: int = 10000
const MAX_FIELD_LENGTH: int = 4096

const ERR_SCREEN_UNSUPPORTED := "当前桌面不支持截屏"
const ERR_SCREEN_EMPTY := "无法读取主屏画面"
const ERR_SCREEN_MACOS_PERM := "无法读取主屏画面，请在 macOS 系统设置中授予录屏权限"
const ERR_SCREEN_TOO_LARGE := "截图编码失败或超出 MaiBot 的大小限制"
const ERR_APPS_UNSUPPORTED := "当前桌面不支持读取运行中的应用"
const ERR_APPS_TOO_MANY := "运行中的进程数量超出 MaiBot 的查询限制"
const PREFIX_CAPTURE := "截屏失败："
const PREFIX_APPLICATIONS := "读取运行中的应用失败："


static func is_screen_capture_supported() -> bool:
	## Supports native Windows and native macOS display servers when screen capture is available.
	## Always returns false on web, mobile, headless, or unsupported display servers.
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return false
	var os_n := OS.get_name()
	var ds_n := DisplayServer.get_name()
	if os_n == "Windows" and ds_n == "Windows":
		return true
	if os_n == "macOS" and ds_n == "macOS":
		return DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE)
	return false


static func is_applications_supported() -> bool:
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return false
	return OS.get_name() in ["Windows", "macOS", "Linux", "FreeBSD", "NetBSD", "OpenBSD"]


static func get_platform_capabilities() -> Dictionary:
	var os_n := OS.get_name()
	var ds_n := DisplayServer.get_name()
	var cap_ok := is_screen_capture_supported()
	var app_ok := is_applications_supported()
	var app_titles := (os_n == "Windows" and app_ok)
	var screen_note := "当前平台不支持截屏"
	if cap_ok:
		if os_n == "macOS":
			screen_note = "支持主屏截屏（需 macOS 录屏权限）"
		else:
			screen_note = "支持主屏截屏"
	var app_note := "当前平台不支持读取应用"
	if app_ok:
		if app_titles:
			app_note = "支持进程名与窗口标题"
		elif os_n == "macOS":
			app_note = "支持进程名（不含窗口标题）"
		else:
			app_note = "支持进程名"
	return {
		"os": os_n,
		"display_server": ds_n,
		"screen_capture_supported": cap_ok,
		"screen_capture_note": screen_note,
		"applications_supported": app_ok,
		"app_titles_supported": app_titles,
		"applications_note": app_note,
	}


static func capture_primary_screen() -> Dictionary:
	## Returns {"ok": true, "png": PackedByteArray, "captured_at": String} or {"ok": false, "error": String}.
	if not is_screen_capture_supported():
		return {"ok": false, "error": ERR_SCREEN_UNSUPPORTED}
	var image: Image = DisplayServer.screen_get_image(DisplayServer.get_primary_screen())
	if image == null or image.is_empty():
		return {"ok": false, "error": ERR_SCREEN_MACOS_PERM if OS.get_name() == "macOS" else ERR_SCREEN_EMPTY}
	return encode_screen_image(image)


static func encode_screen_image(image: Image, captured_at_unix: float = -1.0) -> Dictionary:
	## Encodes one screen frame exactly like the desktop pet: RGB8, Lanczos downscale to
	## MAX_SCREEN_EDGE, reject empty or over-limit PNGs. Does not mutate `image`.
	if image == null or image.is_empty():
		return {"ok": false, "error": ERR_SCREEN_EMPTY}
	var copy: Image = image.duplicate()
	var width: int = copy.get_width()
	var height: int = copy.get_height()
	var longest: int = maxi(width, height)
	if copy.get_format() != Image.FORMAT_RGB8:
		copy.convert(Image.FORMAT_RGB8)
	if longest > MAX_SCREEN_EDGE:
		var scale: float = float(MAX_SCREEN_EDGE) / float(longest)
		copy.resize(
			maxi(1, int(round(float(width) * scale))),
			maxi(1, int(round(float(height) * scale))),
			Image.INTERPOLATE_LANCZOS
		)
	var png: PackedByteArray = copy.save_png_to_buffer()
	if png.is_empty() or png.size() > MAX_PNG_BYTES:
		return {"ok": false, "error": ERR_SCREEN_TOO_LARGE}
	var stamp: float = captured_at_unix if captured_at_unix >= 0.0 else Time.get_unix_time_from_system()
	return {"ok": true, "png": png, "captured_at": _iso_utc(stamp)}


static func read_running_applications() -> Dictionary:
	## Returns {"ok": true, "items": [{"process": String, "title": String}, ...]} or {"ok": false, "error": String}.
	var raw: Dictionary = _read_process_rows()
	if not bool(raw.get("ok", false)):
		return {"ok": false, "error": String(raw.get("error", ""))}
	var rows: Array = raw.get("rows", [])
	if rows.size() > MAX_APPLICATIONS:
		return {"ok": false, "error": ERR_APPS_TOO_MANY}
	var items: Array = []
	for row in rows:
		var process_name: String = _limit_field(String((row as Dictionary).get("process", "")))
		if process_name.is_empty():
			continue
		items.append({
			"process": process_name,
			"title": _limit_field(String((row as Dictionary).get("title", ""))),
		})
	return {"ok": true, "items": items}


static func capture_screen_ack() -> Dictionary:
	## Ack payload for a `capture_screen` command: {"result": {"base64", "captured_at"}} or {"error"}.
	var shot: Dictionary = capture_primary_screen()
	if not bool(shot.get("ok", false)):
		return {"error": PREFIX_CAPTURE + String(shot.get("error", ERR_SCREEN_UNSUPPORTED))}
	return {
		"result": {
			"base64": Marshalls.raw_to_base64(shot["png"] as PackedByteArray),
			"captured_at": String(shot["captured_at"]),
		}
	}


static func applications_ack() -> Dictionary:
	## Ack payload for an `applications` command: {"result": {"items": [...]}} or {"error"}.
	var apps: Dictionary = read_running_applications()
	if not bool(apps.get("ok", false)):
		return {"error": PREFIX_APPLICATIONS + String(apps.get("error", ""))}
	return {"result": {"items": apps.get("items", [])}}


static func _read_process_rows() -> Dictionary:
	if OS.has_feature("web"):
		return {"ok": false, "error": "当前桌面不支持读取运行中的应用"}
	if OS.get_name() == "Windows":
		return _read_windows_process_rows()
	if OS.get_name() == "Linux":
		var proc_res := _read_linux_proc_rows()
		if bool(proc_res.get("ok", false)):
			return proc_res
	return _read_ps_process_rows()


static func _read_linux_proc_rows() -> Dictionary:
	var da := DirAccess.open("/proc")
	if da == null:
		return {"ok": false, "error": "无法访问 /proc"}
	var rows: Array = []
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if da.current_is_dir() and entry.is_valid_int():
			var proc_dir := "/proc/" + entry
			var pname := ""
			var exe_target := da.read_link(proc_dir + "/exe")
			if not exe_target.is_empty():
				if exe_target.ends_with(" (deleted)"):
					exe_target = exe_target.substr(0, exe_target.length() - 10)
				pname = exe_target.get_file().strip_edges()
			if pname.is_empty():
				var cmd_bytes := FileAccess.get_file_as_bytes(proc_dir + "/cmdline")
				if not cmd_bytes.is_empty():
					var nul_i := cmd_bytes.find(0)
					var arg0_bytes := cmd_bytes.slice(0, nul_i) if nul_i >= 0 else cmd_bytes
					var arg0 := arg0_bytes.get_string_from_utf8().strip_edges()
					if not arg0.is_empty():
						pname = arg0.split(" ", false, 1)[0].get_file().strip_edges()
			if pname.is_empty():
				pname = FileAccess.get_file_as_string(proc_dir + "/comm").strip_edges()
			if not pname.is_empty():
				rows.append({"process": pname, "title": ""})
				if rows.size() > MAX_APPLICATIONS:
					break
		entry = da.get_next()
	da.list_dir_end()
	if rows.is_empty():
		return {"ok": false, "error": "/proc 未返回任何运行中进程"}
	return {"ok": true, "rows": rows}


static func _read_ps_process_rows() -> Dictionary:
	var out: Array = []
	var code: int = OS.execute("ps", ["-axo", "comm="], out)
	if code != 0 or out.is_empty():
		return {"ok": false, "error": "无法列出运行中的进程（ps 退出码 %d）" % code}
	var rows: Array = []
	for line in String(out[0]).split("\n", false):
		var path: String = line.strip_edges()
		if path.is_empty():
			continue
		rows.append({"process": path.get_file(), "title": ""})
		if rows.size() > MAX_APPLICATIONS:
			break
	return {"ok": true, "rows": rows}


static func _read_windows_process_rows() -> Dictionary:
	var script: String = (
		"[Console]::OutputEncoding=[Text.Encoding]::UTF8; "
		+ "Get-Process | ForEach-Object { $_.ProcessName + [char]9 + ($_.MainWindowTitle -replace '[\r\n\t]+', ' ') }"
	)
	var out: Array = []
	var code: int = OS.execute("powershell", ["-NoProfile", "-NonInteractive", "-Command", script], out)
	if code == 0 and not out.is_empty():
		var rows: Array = []
		for line in String(out[0]).split("\n", false):
			var clean: String = line.strip_edges(false, true)
			if clean.is_empty():
				continue
			var tab: int = clean.find("\t")
			var process_name: String = clean if tab < 0 else clean.substr(0, tab)
			var title: String = "" if tab < 0 else clean.substr(tab + 1)
			rows.append({"process": process_name, "title": title})
			if rows.size() > MAX_APPLICATIONS:
				break
		if not rows.is_empty():
			return {"ok": true, "rows": rows}
	out.clear()
	code = OS.execute("tasklist", ["/FO", "CSV", "/NH"], out)
	if code != 0 or out.is_empty():
		return {"ok": false, "error": "无法列出运行中的进程（tasklist 退出码 %d）" % code}
	var rows2: Array = []
	for line in String(out[0]).split("\n", false):
		var clean2: String = line.strip_edges()
		if not clean2.begins_with("\""):
			continue
		var end_q: int = clean2.find("\"", 1)
		if end_q <= 1:
			continue
		var exe: String = clean2.substr(1, end_q - 1)
		if exe.to_lower().ends_with(".exe"):
			exe = exe.substr(0, exe.length() - 4)
		rows2.append({"process": exe, "title": ""})
		if rows2.size() > MAX_APPLICATIONS:
			break
	return {"ok": true, "rows": rows2}


static func _limit_field(value: String) -> String:
	return value if value.length() <= MAX_FIELD_LENGTH else value.left(MAX_FIELD_LENGTH)


static func _iso_utc(unix_sec: float) -> String:
	return Time.get_datetime_string_from_unix_time(int(floor(unix_sec)), false) + "Z"
