# snapshot_discard_test.gd — 硬编码快照值 + 丢弃返回值检测（W-hardcode-audit）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/snapshot_discard_test.gd
# LIVE 驱动：注入活持有者/事件 → 断言 HUD 快照/comm/audio 反射（修复前硬编码或丢弃 → 败）。
# (1) faf 模式横幅：_last_hud mode == faf（此前快照硬编码 "recon"）
# (2) friendlies → radar.fafN（此前快照硬编码 []）
# (3) msl_target+lock_t → warn lock + lock 块（此前丢弃 msl_target/lock_t）
# (4) pod on → _last_hud pod.on（此前丢弃 pod 态）
# (5) X 自律 → yuki.active（此前丢弃 yuki）
# (6) 设施弹玩家命中 → player hp 降（此前 player_hits 返回但 hp 无写者）
# (7) CIWS 接战 comm（此前 update_ciws 返回 radio 被丢弃）
# (8) EMP 警告音 play_counts warn（此前 update_env sfx 被丢弃）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")

func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node
	for c in node.get_children():
		var r := _find_button(c, text)
		if r != null:
			return r
	return null

func _key(code: int, pressed: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	return ev

func _initialize() -> void:
	var fails := 0
	# --- recon 实例：(2)-(8) ---
	var m: Node = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	_find_button(m.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	var glue = m.get("_glue")
	var combat = m.get("_combat")
	var pp: Dictionary = combat.st["player"]
	var px := float(pp.get("x", 0.0))
	var pz := float(pp.get("z", 0.0))
	var py := float(pp.get("y", 0.0))
	# (2) friendlies → radar fafN
	combat.st["friendlies"].append({
		"alive": true, "type": "faf", "x": px + 300.0, "y": py, "z": pz - 300.0})
	# (3) lock 块
	var en: Dictionary = {
		"alive": true, "type": "delta", "ai": "patrol", "hp": 30.0,
		"x": px + 400.0, "y": py, "z": pz - 400.0, "dying": 0.0}
	combat.st["enemies"].append(en)
	combat.st["msl_target"] = en
	combat.st["lock_t"] = 1.0
	# (4) pod on
	Input.parse_input_event(_key(KEY_V, true))
	await process_frame
	Input.parse_input_event(_key(KEY_V, false))
	# (5) yuki on
	Input.parse_input_event(_key(KEY_X, true))
	await process_frame
	Input.parse_input_event(_key(KEY_X, false))
	for i in range(6):
		await process_frame
	var hud: Dictionary = m.get("_last_hud")
	var radar: Dictionary = hud.get("radar", {})
	if int(radar.get("fafN", 0)) < 1:
		fails += 1
		print("FAIL (2) friendlies not in radar: fafN=", radar.get("fafN"))
	if str(hud.get("warn", "")) != "lock" or hud.get("lock", null) == null:
		fails += 1
		print("FAIL (3) warn/lock inert: warn=", hud.get("warn"))
	var podh_v: Variant = hud.get("pod", null)
	var podh: Dictionary = podh_v if podh_v != null else {}
	if float(podh.get("fov", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (4) pod inert: ", podh)
	var yuki: Dictionary = hud.get("yuki", {})
	if not bool(yuki.get("active", false)):
		fails += 1
		print("FAIL (5) yuki inert: ", yuki)
	# (6) 设施弹玩家命中 → hp 降
	combat.st["fac_bullets"].append({
		"alive": true, "tgtPlayer": true, "x": px, "y": py, "z": pz + 100.0,
		"vx": 0.0, "vy": 0.0, "vz": -400.0, "t": 0.0, "life": 9.0, "dmg": 2.0})
	for i in range(6):
		await process_frame
	if float(pp.get("hp", 100.0)) >= 100.0:
		fails += 1
		print("FAIL (6) fac bullet player hit inert: hp=", pp.get("hp"))
	# (7) CIWS comm：hostile 导弹入 ciws 射程
	var ciws: Array = glue.ciws_ents
	if ciws.is_empty():
		fails += 1
		print("FAIL (7) no ciws ents")
	else:
		var c0: Dictionary = ciws[0]
		combat.st["missiles"].append({
			"alive": true, "hostile": true,
			"x": float(c0["x"]) + 1000.0, "y": float(c0["y"]) + 300.0, "z": float(c0["z"]),
			"vx": -400.0, "vy": 0.0, "vz": 0.0, "t": 0.0, "life": 6.0, "r": 20.0, "id": 902})
		var comm_seen := false
		for i in range(400):
			await process_frame
			for r_v in combat.radio.rows:
				if str((r_v as Dictionary).get("text", "")).contains("CIWS ACTIVE"):
					comm_seen = true
					break
			if comm_seen:
				break
		if not comm_seen:
			fails += 1
			print("FAIL (7) ciws comm never propagated")
	# (8) EMP sfx
	var es: Dictionary = m.get("_env_state")
	(es.get("env_i", {}) as Dictionary)["emp_cd"] = 0.5
	var audio = m.get("_audio")
	var sfx_seen := false
	for i in range(400):
		await process_frame
		if int((audio.play_counts as Dictionary).get("warn", 0)) > 0:
			sfx_seen = true
			break
	if not sfx_seen:
		fails += 1
		print("FAIL (8) emp sfx never played")
	m.free()
	await process_frame
	# --- (1) faf 实例：mode 横幅 ---
	var m2: Node = MainScene.instantiate()
	root.add_child(m2)
	await process_frame
	await process_frame
	_find_button(m2.get("_title"), "FAF 空战模式（低空）").pressed.emit()
	for i in range(10):
		await process_frame
	if str(m2.get("_last_hud").get("mode", "")) != "faf":
		fails += 1
		print("FAIL (1) faf mode banner inert: ", m2.get("_last_hud").get("mode"))
	m2.free()
	print("snapshot_discard_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)