extends RefCounted
class_name ValleyDesktopCaps
## Desktop capabilities requested by MaiBot's desktop-pet protocol, ported from MaiBot.Godot's
## GodotScreenCapture and RunningApplications, extended for multi-monitor capture, Linux X11
## capture, macOS CoreGraphics window titles, macOS Screen Recording settings jump, and
## readable running-application summaries for opt-in sharing.
##   - capture_screen(screen_index): one PNG frame of the selected (or primary) screen, RGB8,
##     longest edge <= 1920, 1 B .. 16 MiB.
##   - read_running_applications(): process names of running applications, plus window titles
##     on Windows and macOS (on macOS, window titles require Screen Recording permission and
##     gracefully degrade to empty strings without prompting Accessibility/Automation).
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
const MACOS_SCREEN_PERM_URL := "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"

const _SYSTEM_NOISE_PROCS := {
	"launchd": true, "kernel_task": true, "windowserver": true, "loginwindow": true,
	"dock": true, "systemuiserver": true, "controlcenter": true, "notificationcenter": true,
	"cfprefsd": true, "distnoted": true, "mds": true, "mds_stores": true, "mdworker": true,
	"mdworker_shared": true, "coreaudiod": true, "coreduetd": true, "bluetoothd": true,
	"airportd": true, "configd": true, "trustd": true, "securityd": true, "tccd": true,
	"opendirectoryd": true, "fseventsd": true, "syslogd": true, "logd": true,
	"powerd": true, "thermald": true, "usbd": true, "diskarbitrationd": true,
	"ps": true, "osascript": true, "sh": true, "zsh": true, "bash": true,
	"svchost": true, "conhost": true, "csrss": true, "lsass": true, "wininit": true,
	"winlogon": true, "services": true, "smss": true, "dwm": true, "sihost": true,
	"ctfmon": true, "runtimebroker": true, "taskhostw": true, "fontdrvhost": true,
	"searchindexer": true, "audiodg": true, "spoolsv": true, "system": true, "idle": true,
	"systemd": true, "dbus-daemon": true, "init": true, "kthreadd": true,
	"xorg": true, "xwayland": true, "pipewire": true, "wireplumber": true, "pulseaudio": true,
}

const _MACOS_CG_WINDOW_JXA := (
	"ObjC.import('CoreGraphics');"
	+ "ObjC.import('Foundation');"
	+ "var raw=$.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly|$.kCGWindowListExcludeDesktopElements,0);"
	+ "var arr=raw?ObjC.deepUnwrap(ObjC.castRefToObject(raw)):[];"
	+ "var out=[];"
	+ "for(var i=0;i<(arr?arr.length:0);i++){"
	+ "var w=arr[i];"
	+ "if(!w||Number(w.kCGWindowLayer||0)!==0)continue;"
	+ "var pid=Number(w.kCGWindowOwnerPID||0);"
	+ "if(pid<=0)continue;"
	+ "var owner=String(w.kCGWindowOwnerName||'').replace(/[\\r\\n\\t]+/g,' ').trim();"
	+ "var title=String(w.kCGWindowName||'').replace(/[\\r\\n\\t]+/g,' ').trim();"
	+ "out.push(pid+'\\t'+owner+'\\t'+title);"
	+ "}"
	+ "out.join('\\n');"
)


static func is_screen_capture_supported_for(os_n: String, ds_n: String, has_feature: bool, restricted_platform: bool) -> bool:
	## Pure platform gate helper (also unit-testable across OS/DisplayServer combinations).
	if restricted_platform or ds_n == "headless" or ds_n.is_empty():
		return false
	if os_n == "Windows" and ds_n == "Windows":
		return true
	if os_n == "macOS" and ds_n == "macOS":
		return has_feature
	if os_n in ["Linux", "FreeBSD", "NetBSD", "OpenBSD"]:
		return has_feature
	return false


static func is_screen_capture_supported() -> bool:
	## Supports native Windows, native macOS, and Linux/BSD display servers with screen capture
	## (e.g. X11). Always returns false on web, mobile, headless, Wayland without capture, etc.
	var restricted := OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios")
	var has_feat := DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE)
	return is_screen_capture_supported_for(OS.get_name(), DisplayServer.get_name(), has_feat, restricted)


static func is_applications_supported() -> bool:
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return false
	return OS.get_name() in ["Windows", "macOS", "Linux", "FreeBSD", "NetBSD", "OpenBSD"]


static func list_screens() -> Array[Dictionary]:
	## Lists available desktop displays for multi-monitor selection.
	var out: Array[Dictionary] = []
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return out
	if DisplayServer.get_name() == "headless":
		return out
	var count := DisplayServer.get_screen_count()
	if count <= 0:
		return out
	var primary := DisplayServer.get_primary_screen()
	for i in range(count):
		var sz := DisplayServer.screen_get_size(i)
		var pos := DisplayServer.screen_get_position(i)
		var is_p := (i == primary)
		var label := "主屏" if is_p else ("屏幕%d" % (i + 1))
		out.append({
			"index": i,
			"primary": is_p,
			"size": sz,
			"position": pos,
			"label": label,
			"detail": "%s (%d×%d)" % [label, sz.x, sz.y] if (sz.x > 0 and sz.y > 0) else label,
		})
	return out


static func resolve_screen_index(screen_index: int = -1) -> int:
	if DisplayServer.get_name() == "headless":
		return 0
	var count := DisplayServer.get_screen_count()
	if screen_index >= 0 and screen_index < count:
		return screen_index
	return maxi(0, DisplayServer.get_primary_screen())


static func open_screen_permission_settings() -> Dictionary:
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return {"ok": false, "error": "当前平台不支持系统权限跳转"}
	if OS.get_name() != "macOS":
		return {"ok": false, "error": "仅 macOS 需要系统录屏权限设置"}
	if DisplayServer.get_name() == "headless":
		return {"ok": false, "error": "无头模式无法打开系统设置"}
	var err := OS.shell_open(MACOS_SCREEN_PERM_URL)
	if err != OK:
		return {"ok": false, "error": "无法打开系统设置，请手动前往隐私与安全性开启录屏权限"}
	return {"ok": true}


static func get_platform_capabilities() -> Dictionary:
	var os_n := OS.get_name()
	var ds_n := DisplayServer.get_name()
	var restricted := OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios")
	var cap_ok := is_screen_capture_supported()
	var app_ok := is_applications_supported()
	var app_titles := (os_n in ["Windows", "macOS"] and app_ok)
	var screens := list_screens()
	var screen_note := "当前平台不支持截屏"
	if cap_ok:
		if os_n == "macOS":
			screen_note = "支持多屏截屏（需 macOS 录屏权限）" if screens.size() > 1 else "支持截屏（需 macOS 录屏权限）"
		elif os_n in ["Linux", "FreeBSD", "NetBSD", "OpenBSD"]:
			screen_note = "支持多屏截屏（%s）" % ds_n if screens.size() > 1 else "支持截屏（%s）" % ds_n
		else:
			screen_note = "支持多屏截屏" if screens.size() > 1 else "支持主屏截屏"
	elif os_n in ["Linux", "FreeBSD", "NetBSD", "OpenBSD"] and ds_n == "Wayland":
		screen_note = "Wayland 暂不支持截屏（X11 可用）"
	var app_note := "当前平台不支持读取应用"
	if app_ok:
		if os_n == "Windows" or os_n == "macOS":
			app_note = "支持进程名与窗口标题"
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
		"screen_count": screens.size(),
		"multi_screen_supported": cap_ok and screens.size() > 1,
		"permission_settings_supported": (os_n == "macOS" and not restricted and ds_n != "headless"),
	}


static func can_use_worker_threads() -> bool:
	return not OS.has_feature("web")


static func capture_primary_screen() -> Dictionary:
	return capture_screen(-1)


static func grab_screen_image(screen_index: int = -1) -> Dictionary:
	## Main-thread display grab ONLY. Pair with `submit_encode_screen_job` to keep Lanczos
	## downscaling and PNG/Base64 encoding off the main rendering thread.
	if not is_screen_capture_supported():
		return {"ok": false, "error": ERR_SCREEN_UNSUPPORTED, "needs_macos_permission": false}
	var target_idx := resolve_screen_index(screen_index)
	var image: Image = DisplayServer.screen_get_image(target_idx)
	if image == null or image.is_empty():
		var is_mac := (OS.get_name() == "macOS")
		return {
			"ok": false,
			"error": ERR_SCREEN_MACOS_PERM if is_mac else ERR_SCREEN_EMPTY,
			"needs_macos_permission": is_mac,
		}
	return {
		"ok": true,
		"image": image,
		"screen_index": target_idx,
		"screen_width": image.get_width(),
		"screen_height": image.get_height(),
	}


static func capture_screen(screen_index: int = -1) -> Dictionary:
	## Returns {"ok": true, "png": PackedByteArray, "captured_at": String, "screen_index": int,
	##          "width": int, "height": int, "screen_width": int, "screen_height": int}
	## or {"ok": false, "error": String, "needs_macos_permission": bool}.
	var grab := grab_screen_image(screen_index)
	if not bool(grab.get("ok", false)):
		return grab
	var enc := encode_screen_image(grab["image"] as Image)
	if not bool(enc.get("ok", false)):
		enc["needs_macos_permission"] = false
		return enc
	enc["screen_index"] = int(grab.get("screen_index", 0))
	enc["screen_width"] = int(grab.get("screen_width", 0))
	enc["screen_height"] = int(grab.get("screen_height", 0))
	return enc


static func _encode_screen_worker_result(image: Image, screen_index: int, screen_label: String, raw_w: int, raw_h: int) -> Dictionary:
	## Thread-safe pure CPU helper safe to run inside WorkerThreadPool.
	var enc := encode_screen_image(image)
	if not bool(enc.get("ok", false)):
		return {
			"ok": false,
			"error": PREFIX_CAPTURE + String(enc.get("error", ERR_SCREEN_EMPTY)),
			"needs_macos_permission": false,
		}
	var ack := build_screen_ack_from_capture(enc)
	var ack_res_d: Dictionary = ack.get("result", {}) as Dictionary
	return {
		"ok": true,
		"png": enc["png"] as PackedByteArray,
		"base64": String(ack_res_d.get("base64", "")),
		"captured_at": String(enc.get("captured_at", "")),
		"width": int(enc.get("width", 0)),
		"height": int(enc.get("height", 0)),
		"screen_index": screen_index,
		"screen_label": screen_label,
		"screen_width": raw_w if raw_w > 0 else int(enc.get("width", 0)),
		"screen_height": raw_h if raw_h > 0 else int(enc.get("height", 0)),
		"ack_result": ack_res_d,
	}


static func _read_apps_worker_result() -> Dictionary:
	## Thread-safe process & window-title scan safe to run inside WorkerThreadPool.
	var apps := read_running_applications()
	if not bool(apps.get("ok", false)):
		return {"ok": false, "error": PREFIX_APPLICATIONS + String(apps.get("error", ""))}
	return {"ok": true, "items": apps.get("items", [])}


static func submit_encode_screen_job(
	image: Image,
	screen_index: int = 0,
	screen_label: String = "主屏",
	raw_w: int = 0,
	raw_h: int = 0,
	force_sync: bool = false
) -> Dictionary:
	## Submits RGB8 conversion + Lanczos resize + PNG/Base64 encoding to WorkerThreadPool
	## (falls back synchronously on Web or when force_sync=true).
	var box: Dictionary = {"result": {}}
	if force_sync or not can_use_worker_threads():
		box["result"] = _encode_screen_worker_result(image, screen_index, screen_label, raw_w, raw_h)
		return {"task_id": -1, "box": box, "used_worker": false}
	var tid: int = WorkerThreadPool.add_task(func() -> void:
		box["result"] = _encode_screen_worker_result(image, screen_index, screen_label, raw_w, raw_h)
	)
	return {"task_id": tid, "box": box, "used_worker": true}


static func submit_read_applications_job(force_sync: bool = false) -> Dictionary:
	## Submits OS process/window-title enumeration to WorkerThreadPool
	## (falls back synchronously on Web or when force_sync=true).
	var box: Dictionary = {"result": {}}
	if force_sync or not can_use_worker_threads():
		box["result"] = _read_apps_worker_result()
		return {"task_id": -1, "box": box, "used_worker": false}
	var tid: int = WorkerThreadPool.add_task(func() -> void:
		box["result"] = _read_apps_worker_result()
	)
	return {"task_id": tid, "box": box, "used_worker": true}


static func poll_job(job: Dictionary) -> Dictionary:
	## Non-blocking poll; reaps completed WorkerThreadPool task handle cleanly before reading result.
	var tid := int(job.get("task_id", -1))
	var box: Dictionary = job.get("box", {}) as Dictionary
	if tid < 0:
		return {"done": true, "result": box.get("result", {})}
	if not WorkerThreadPool.is_task_completed(tid):
		return {"done": false}
	WorkerThreadPool.wait_for_task_completion(tid)
	job["task_id"] = -1
	return {"done": true, "result": box.get("result", {})}


static func wait_job(job: Dictionary) -> Dictionary:
	## Blocks until a submitted WorkerThreadPool job finishes and reaps its handle.
	var tid := int(job.get("task_id", -1))
	var box: Dictionary = job.get("box", {}) as Dictionary
	if tid >= 0:
		WorkerThreadPool.wait_for_task_completion(tid)
		job["task_id"] = -1
	return box.get("result", {}) as Dictionary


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
	var out_w: int = copy.get_width()
	var out_h: int = copy.get_height()
	var png: PackedByteArray = copy.save_png_to_buffer()
	if png.is_empty() or png.size() > MAX_PNG_BYTES:
		return {"ok": false, "error": ERR_SCREEN_TOO_LARGE}
	var stamp: float = captured_at_unix if captured_at_unix >= 0.0 else Time.get_unix_time_from_system()
	return {
		"ok": true,
		"png": png,
		"captured_at": _iso_utc(stamp),
		"width": out_w,
		"height": out_h,
	}


static func build_screen_ack_from_capture(shot: Dictionary) -> Dictionary:
	if not bool(shot.get("ok", false)):
		return {"error": PREFIX_CAPTURE + String(shot.get("error", ERR_SCREEN_UNSUPPORTED))}
	return {
		"result": {
			"base64": Marshalls.raw_to_base64(shot["png"] as PackedByteArray),
			"captured_at": String(shot["captured_at"]),
		}
	}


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


static func summarize_running_applications(items: Array, max_items: int = 8) -> Dictionary:
	## Builds a concise, human-readable list of active user-facing apps for preview & opt-in sharing.
	## Prioritizes apps with non-empty window titles, skips OS/daemon noise, and deduplicates entries.
	var titled: Array[String] = []
	var untitled: Array[String] = []
	var seen_titled_keys: Dictionary = {}
	var seen_titled_procs: Dictionary = {}
	var seen_untitled_procs: Dictionary = {}
	var titled_count: int = 0
	for iv in items:
		if not (iv is Dictionary):
			continue
		var d := iv as Dictionary
		var proc := String(d.get("process", "")).strip_edges()
		var title := String(d.get("title", "")).strip_edges().replace("\n", " ").replace("\r", " ").replace("\t", " ")
		if proc.is_empty():
			continue
		var proc_lo := proc.to_lower()
		if _is_system_noise_process(proc_lo) and title.is_empty():
			continue
		if not title.is_empty():
			var t_disp := title if title.length() <= 32 else (title.left(31) + "…")
			var key := "%s|%s" % [proc_lo, t_disp.to_lower()]
			if seen_titled_keys.has(key):
				continue
			seen_titled_keys[key] = true
			seen_titled_procs[proc_lo] = true
			titled_count += 1
			if t_disp.to_lower() == proc_lo:
				titled.append(proc)
			else:
				titled.append("%s「%s」" % [proc, t_disp])
		else:
			if seen_untitled_procs.has(proc_lo):
				continue
			seen_untitled_procs[proc_lo] = true
			untitled.append(proc)

	var entries: Array[String] = []
	for e in titled:
		if entries.size() >= max_items:
			break
		entries.append(e)
	for u in untitled:
		if entries.size() >= max_items:
			break
		if seen_titled_procs.has(u.to_lower()):
			continue
		entries.append(u)
	return {
		"entries": entries,
		"summary_text": "、".join(PackedStringArray(entries)),
		"total_count": items.size(),
		"titled_count": titled_count,
	}


static func _is_system_noise_process(proc_lo: String) -> bool:
	if _SYSTEM_NOISE_PROCS.has(proc_lo):
		return true
	if proc_lo.begins_with("com.apple.") or proc_lo.begins_with("kworker") or proc_lo.begins_with("("):
		return true
	if proc_lo.ends_with("helper") or proc_lo.ends_with(".xpc") or proc_lo.ends_with("agent") or proc_lo.ends_with("daemon"):
		return true
	if "helper (" in proc_lo or "crashpad" in proc_lo or "renderer" in proc_lo:
		return true
	return false


static func capture_screen_ack(screen_index: int = -1) -> Dictionary:
	## Ack payload for a `capture_screen` command: {"result": {"base64", "captured_at"}} or {"error"}.
	var shot: Dictionary = capture_screen(screen_index)
	return build_screen_ack_from_capture(shot)


static func applications_ack() -> Dictionary:
	## Ack payload for an `applications` command: {"result": {"items": [...]}} or {"error"}.
	var apps: Dictionary = read_running_applications()
	if not bool(apps.get("ok", false)):
		return {"error": PREFIX_APPLICATIONS + String(apps.get("error", ""))}
	return {"result": {"items": apps.get("items", [])}}


static func _read_process_rows() -> Dictionary:
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return {"ok": false, "error": ERR_APPS_UNSUPPORTED}
	if OS.get_name() == "Windows":
		return _read_windows_process_rows()
	if OS.get_name() == "macOS":
		return _read_macos_process_rows()
	if OS.get_name() == "Linux":
		var proc_res := _read_linux_proc_rows()
		if bool(proc_res.get("ok", false)):
			return proc_res
	return _read_ps_process_rows()


static func _read_macos_process_rows() -> Dictionary:
	var out: Array = []
	var code: int = OS.execute("ps", ["-axo", "pid=,comm="], out)
	if code != 0 or out.is_empty():
		return _read_ps_process_rows()
	var ps_rows: Array = []
	for line in String(out[0]).split("\n", false):
		var clean := line.strip_edges()
		if clean.is_empty():
			continue
		var sp := clean.find(" ")
		if sp <= 0:
			continue
		var pid_s := clean.substr(0, sp).strip_edges()
		if not pid_s.is_valid_int():
			continue
		var comm := clean.substr(sp + 1).strip_edges()
		var pname := comm.get_file().strip_edges()
		if pname.is_empty():
			continue
		ps_rows.append({"pid": int(pid_s), "process": pname})
		if ps_rows.size() > MAX_APPLICATIONS:
			break
	var win_rows := _read_macos_window_rows()
	return {"ok": true, "rows": _merge_macos_window_titles(ps_rows, win_rows)}


static func _read_macos_window_rows() -> Array:
	## Uses built-in macOS JXA + CoreGraphics CGWindowListCopyWindowInfo (layer 0 standard windows).
	## Never calls System Events (zero Automation/Accessibility TCC dialogs). Without Screen Recording
	## permission, macOS simply leaves kCGWindowName empty so callers degrade gracefully.
	var out: Array = []
	var code: int = OS.execute("/usr/bin/osascript", ["-l", "JavaScript", "-e", _MACOS_CG_WINDOW_JXA], out)
	if code != 0 or out.is_empty():
		return []
	var rows: Array = []
	for line in String(out[0]).split("\n", false):
		var clean := line.strip_edges(false, true)
		if clean.is_empty():
			continue
		var parts := clean.split("\t", true, 2)
		if parts.size() < 3 or not parts[0].strip_edges().is_valid_int():
			continue
		rows.append({
			"pid": int(parts[0].strip_edges()),
			"owner": parts[1].strip_edges(),
			"title": parts[2].strip_edges(),
		})
	return rows


static func _merge_macos_window_titles(ps_rows: Array, win_rows: Array) -> Array:
	## Attaches frontmost non-empty window titles by PID; preserves all ps processes.
	var title_by_pid: Dictionary = {}
	var owner_by_pid: Dictionary = {}
	for wv in win_rows:
		if not (wv is Dictionary):
			continue
		var wd := wv as Dictionary
		var pid := int(wd.get("pid", 0))
		if pid <= 0:
			continue
		var owner := String(wd.get("owner", "")).replace("\r", " ").replace("\n", " ").replace("\t", " ").strip_edges()
		var title := String(wd.get("title", "")).replace("\r", " ").replace("\n", " ").replace("\t", " ").strip_edges()
		if not owner.is_empty() and not owner_by_pid.has(pid):
			owner_by_pid[pid] = owner
		if not title.is_empty() and not title_by_pid.has(pid):
			title_by_pid[pid] = title

	var merged: Array = []
	var seen_pids: Dictionary = {}
	for rv in ps_rows:
		if not (rv is Dictionary):
			continue
		var rd := rv as Dictionary
		var pid := int(rd.get("pid", 0))
		var proc := String(rd.get("process", "")).strip_edges()
		if proc.is_empty():
			continue
		seen_pids[pid] = true
		var title := String(title_by_pid.get(pid, ""))
		merged.append({"process": proc, "title": title})
		if merged.size() > MAX_APPLICATIONS:
			return merged

	for pid_v in title_by_pid.keys():
		var pid := int(pid_v)
		if seen_pids.has(pid):
			continue
		var owner := String(owner_by_pid.get(pid, "")).strip_edges()
		if owner.is_empty():
			continue
		merged.append({"process": owner, "title": String(title_by_pid[pid_v])})
		if merged.size() > MAX_APPLICATIONS:
			break
	return merged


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
