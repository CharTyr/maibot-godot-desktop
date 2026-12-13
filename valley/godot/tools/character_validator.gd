extends SceneTree
## Mai Valley v3 · r32 Phase 1 · 命令行角色包合规校验工具
## 用法:
##   godot --headless --audio-driver Dummy --path godot -s tools/character_validator.gd
##   godot --headless --audio-driver Dummy --path godot -s tools/character_validator.gd -- --dir user://characters/my_oc

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var cat := ValleyCatalog.new()
	cat.load_all()
	var reg := ValleyCharacterRegistry.new(cat)

	var u_args := OS.get_cmdline_user_args()
	var target_dir := ""
	var strict_black := true
	for i in range(u_args.size()):
		if u_args[i] == "--dir" and i + 1 < u_args.size():
			target_dir = u_args[i + 1]
		elif u_args[i] == "--allow-auto-sanitize-black":
			strict_black = false

	var failures := 0
	var checked := 0

	if not target_dir.is_empty():
		checked = 1
		var spec_d: Dictionary = ValleyCharacterRegistry._read_dir_spec_or_infer(target_dir, target_dir.get_file())
		var imgs: Dictionary = ValleyCharacterRegistry.collect_images_from_directory(spec_d, target_dir)
		var rep: Dictionary = ValleyCharacterValidator.validate_pack_images(spec_d, imgs, cat, strict_black)
		_print_report(target_dir, rep)
		if not bool(rep.get("ok", false)):
			failures += 1
	else:
		for cid in reg.list_character_ids():
			checked += 1
			var rec: Dictionary = reg.get_character_record(cid, false)
			var rep: Dictionary = rec.get("validation", {})
			_print_report("%s (%s)" % [cid, String(rec.get("source", ""))], rep)
			if not bool(rep.get("ok", false)):
				failures += 1

	print("CHARACTER_VALIDATOR checked=", checked, " failures=", failures)
	quit(1 if failures > 0 else 0)


func _print_report(label: String, rep: Dictionary) -> void:
	var ok: bool = bool(rep.get("ok", false))
	var status: String = "PASS" if ok else "FAIL"
	print("%s [%s] tier=%s height=%s black_px=%s rig=%s" % [
		status,
		label,
		str(rep.get("tier", -1)),
		str(rep.get("strict_height_px", 46)),
		str(rep.get("pure_black_px", -1)),
		JSON.stringify(rep.get("detected_rig", {}))
	])
	for err in rep.get("errors", []):
		print("  ERROR: ", err)
	for warn in rep.get("warnings", []):
		print("  WARN : ", warn)
