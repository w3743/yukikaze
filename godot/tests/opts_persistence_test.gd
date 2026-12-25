# opts_persistence_test.gd — 缺口 3：跨进程设置持久化（W-gap3）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/opts_persistence_test.gd
# 父进程 TitleUICls.opts_save 写 distinctive 值 → OS.execute 子进程（opts_probe.gd）
# opts_load 读回 → 断言跨进程持久（user://yukikaze_opts.cfg）。
# 退出码：全过 0，否则 1。
extends SceneTree

const TitleUICls := preload("res://scripts/game/title_ui.gd")

func _initialize() -> void:
	var fails := 0
	var distinctive := {
		"sens": 1.7, "vol": 0.35, "diff": "hard", "hud": false, "invert_y": true,
		"res": 3,
	}
	TitleUICls.opts_save(distinctive)
	var proj := ProjectSettings.globalize_path("res://")
	var args := PackedStringArray([
		"--headless", "--path", proj, "--script", "res://tests/opts_probe.gd"])
	var out := []
	var rc := OS.execute(OS.get_executable_path(), args, out, true)
	if rc != 0:
		fails += 1
		print("FAIL: child probe rc=", rc, " out=", out)
	else:
		var text := ""
		var joined := ""
		for line in out:
			joined += str(line)
		var at := joined.find("OPTSPROBE ")
		if at >= 0:
			var rest := joined.substr(at + 10)
			text = rest.substr(0, rest.find("
") if rest.find("
") >= 0 else rest.length())
		var loaded: Variant = JSON.parse_string(text)
		if loaded == null or not (loaded is Dictionary):
			fails += 1
			print("FAIL: probe parse: ", text)
		else:
			var ld: Dictionary = loaded
			if float(ld.get("sens", 0.0)) != 1.7 or float(ld.get("vol", 0.0)) != 0.35 \
					or str(ld.get("diff", "")) != "hard" \
					or bool(ld.get("hud", true)) or not bool(ld.get("invert_y", false)) \
					or int(ld.get("res", -1)) != 3:
				fails += 1
				print("FAIL cross-process opts: ", ld)
	# 恢复默认以免污染后续套件
	TitleUICls.opts_save({
		"sens": 1.0, "vol": 0.6, "diff": "normal", "hud": true, "invert_y": false,
		"res": 0,
	})
	print("opts_persistence_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)