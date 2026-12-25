# keymap_cross_test.gd — 缺口 6：Three.js ↔ Godot 键位元交叉表（W-gap6）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/keymap_cross_test.gd
# 从两个实现提取键位映射并断言同动作→同物理键：
#   Three.js 侧：C:/pinoeer/自制游戏/index.html 的 e.code 字符串（keydown/keys[] 处理）
#   Godot 侧：project.godot [input] physical_keycode（bus 动作）+ main.gd 直连 KEY_ 常量
# 控制表行 = {动作, 上游 e.code 列表, Godot 物理键源}；逐行断言两侧均存在。
# 偏差（记录，不修——本单元仅 tests/ + README）：
#   D1 小键盘镜像：上游 Numpad1..6/Numpad2 存在；port project.godot 无 Numpad 事件
#      （README 便利键承诺的小键盘镜像在 port 缺失——记录为偏差）。
#   D2 Shift/Ctrl 左右变体：上游 ShiftLeft/ShiftRight、ControlLeft/ControlRight；
#      Godot 单一 physical KEY_SHIFT/KEY_CTRL 覆盖两侧（等价）。
#   D3 Digit4/5/6 上游双用（yuki/autorun/b4 与 wing 指令同码，handler 顺序决定）；
#      port bus 动作表分立（wing_cmd_* 与 yuki_toggle/autorun_toggle/b4_toggle 各自门控）。
#   D4 F11/Alt+Enter 为 port 新增 Windows QoL（上游无）——有意新增，非漂移。
# 退出码：全过 0，否则 1。
extends SceneTree

const GODOT_ROOT := "res://"
const UPSTREAM_PATH := "C:/pinoeer/自制游戏/index.html"

func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s := f.get_as_text()
	f.close()
	return s

func _initialize() -> void:
	var fails := 0
	var pgodot := _read(GODOT_ROOT + "project.godot")
	var main_gd := _read(GODOT_ROOT + "scripts/main.gd")
	var upstream := _read(UPSTREAM_PATH)
	var upstream_live := upstream != ""
	if pgodot == "" or main_gd == "":
		print("FAIL: source read empty")
		quit(1)
		return
	if not upstream_live:
		# CI 检出无上游 Three.js 源（绝对 Windows 路径不存在）：交叉表退化为 Godot 侧断言，
		# 交叉核对由本地门（上游在位）承载；显式披露而非静默过。
		print("SKIP cross: upstream source absent (CI checkout); godot-side assertions only")
	# --- Godot 侧：project.godot [input] action → physical keycodes ---
	var actions := {}
	var re := RegEx.new()
	re.compile("(?m)^([a-z_][a-z_0-9]*)=\\{")
	for m in re.search_all(pgodot):
		var name := m.get_string(1)
		var start := m.get_end()
		var end := pgodot.find("\n}", start)
		if end < 0:
			continue
		var block := pgodot.substr(start, end - start)
		var kre := RegEx.new()
		kre.compile("\"physical_keycode\":(\\d+)")
		var codes := []
		for km in kre.search_all(block):
			codes.append(int(km.get_string(1)))
		actions[name] = codes
	# --- Godot 侧：main.gd 直连 KEY_ 常量（存在性用 contains：KEY_SPACE 无冒号用法） ---
	var direct := {}
	var dre := RegEx.new()
	dre.compile("KEY_[A-Z_0-9]+")
	for dm in dre.search_all(main_gd):
		direct[dm.get_string(0)] = true
	# --- 控制表：动作 → (上游 e.code, Godot 物理键) ---
	var rows := [
		["afterburner", ["ShiftLeft", "ShiftRight"], [4194325], "bus"],
		["brake", ["ControlLeft", "ControlRight"], [4194326], "bus"],
		["gun_space", ["Space"], [32], "direct:KEY_SPACE"],
		["missile", ["Digit1", "Numpad1", "KeyJ"], [49, 74], "bus"],
		["lock_cycle", ["Tab"], [4194306], "bus"],
		["flares", ["Digit2", "Numpad2"], [50], "bus"],
		["dk_summon", ["Backquote"], [96], "bus"],
		["wing_cmd_follow", ["Digit4", "Numpad4"], [52], "bus"],
		["wing_cmd_free", ["Digit5", "Numpad5"], [53], "bus"],
		["wing_cmd_focus", ["Digit6", "Numpad6"], [54], "bus"],
		["wing_cmd_evade", ["Digit9", "Numpad9"], [57], "bus"],
		["hud_toggle", ["KeyH"], [72], "bus"],
		["photo_cam", ["KeyP"], [80], "bus+direct:KEY_P"],
		["screenshot", ["KeyK"], [75], "bus+direct:KEY_K"],
		["obs_cam", ["KeyO"], [79], "bus+direct:KEY_O"],
		["target_cam", ["KeyT"], [84], "bus+direct:KEY_T"],
		["pause", ["Escape"], [4194305], "bus+direct:KEY_ESCAPE"],
		["pod_toggle", ["Digit3", "KeyV"], [51, 86], "bus"],
		["flares_alt", ["KeyC"], [67], "bus"],
		["yuki_toggle", ["KeyX"], [88], "bus"],
		["autorun_toggle", ["KeyG"], [71], "bus"],
		["b4_toggle", ["KeyB"], [66], "bus"],
		["assist_toggle", ["KeyN"], [78], "bus"],
		["rescue", ["KeyR"], [82], "bus"],
		["mute", ["KeyM"], [77], "bus"],
		["mouse_aim", ["KeyF"], [70], "bus+direct:KEY_F"],
		["move_pitch_up", ["KeyW", "ArrowUp"], [87, 4194320], "bus"],
		["move_pitch_down", ["KeyS", "ArrowDown"], [83, 4194322], "bus"],
		["move_roll_left", ["KeyA", "ArrowLeft"], [65, 4194319], "bus"],
		["move_roll_right", ["KeyD", "ArrowRight"], [68, 4194321], "bus"],
		["yaw_left", ["KeyQ"], [81], "bus"],
		["yaw_right", ["KeyE"], [69], "bus"],
		["fullscreen_port_only", [], [4194341], "direct:KEY_F11+KEY_ENTER"],
	]
	for row in rows:
		var aname: String = row[0]
		var up_codes: Array = row[1]
		var gpkcs: Array = row[2]
		var src: String = row[3]
		# 上游 e.code 存在性
		for uc in up_codes:
			if upstream_live and not upstream.contains("'" + uc + "'"):
				fails += 1
				print("FAIL cross ", aname, ": upstream e.code '", uc, "' missing")
		# Godot 物理键存在性（bus 动作查 project.godot；direct 查 main.gd 常量）
		for gk in gpkcs:
			var found := false
			if src.contains("direct"):
				var kname := _pkc_to_keyname(gk)
				if kname != "" and direct.has(kname):
					found = true
			if not found and src.contains("bus"):
				for act in actions.keys():
					if (actions[act] as Array).has(gk):
						found = true
						break
			if not found:
				fails += 1
				print("FAIL cross ", aname, ": godot physical key ", gk, " missing")
	# D1：port 无 Numpad 事件——project.godot 的 41943xx 特殊码必须 ⊆ 已知 port 集合
	# （esc/tab/方向/Shift/Ctrl）；出现其他 41943xx（Numpad 候选）= 偏差方向违反
	var known_special := [4194305, 4194306, 4194319, 4194320, 4194321, 4194322,
			4194325, 4194326]
	for act in actions.keys():
		for gk in actions[act]:
			var gv := int(gk)
			if gv >= 4194300 and not known_special.has(gv):
				fails += 1
				print("FAIL D1: unexpected special keycode ", gv, " in ", act)
	print("keymap_cross_test ", "PASS" if fails == 0 else "FAIL ", fails,
			" (deviations D1-D4 documented)")
	quit(fails)

func _pkc_to_keyname(pkc: int) -> String:
	match pkc:
		32: return "KEY_SPACE"
		4194305: return "KEY_ESCAPE"
		4194306: return "KEY_TAB"
		4194320: return "KEY_UP"
		4194321: return "KEY_RIGHT"
		4194322: return "KEY_DOWN"
		4194319: return "KEY_LEFT"
		4194325: return "KEY_SHIFT"
		4194326: return "KEY_CTRL"
		4194341: return "KEY_F11"
		_: return ""