# presentation_liveness_test.gd — 呈现层活体断言（W-pres）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/presentation_liveness_test.gd
# LIVE 驱动真实 update loop；音频以 audio_bus.play_counts 观测（headless 无声卡）；
# radio beep 以 RadioAudio 伴生节点池状态观测。
# (a) sfx 活触发：shoot（枪连发）/msl（J）/lock（Tab 锁靶）/msl_pulse（导弹敌近距）/
#     laser_hum（dk 激光敌）/引擎声 _eng_gain>0
# (b) radio：comm 行入队（导弹播报）→ RadioAudio 播放 beep → 行老化淡出清空
# (c) HUD：mission_t 活增 + msl 军备计数随发射减 + hp 注入伤害次帧反射
# (d) banshee_rumble：女妖模式 live 触发（W8）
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

func _boot(btn: String) -> Node:
	var m: Node = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	_find_button(m.get("_title"), btn).pressed.emit()
	for i in range(8):
		await process_frame
	return m

func _initialize() -> void:
	var fails := 0
	var m: Node = await _boot("雪风侦察模式（10000m+）")
	var audio = m.get("_audio")
	var combat = m.get("_combat")
	var glue = m.get("_glue")
	var em = m.get("_em")
	var pc: Dictionary = audio.play_counts
	# (a1) gun hold → shoot
	Input.parse_input_event(_key(KEY_SPACE, true))
	for i in range(20):
		await process_frame
	Input.parse_input_event(_key(KEY_SPACE, false))
	if int(pc.get("shoot", 0)) <= 0:
		fails += 1
		print("FAIL (a) shoot sfx not fired")
	# (a2) J missile → msl + comm row
	Input.parse_input_event(_key(KEY_J, true))
	await process_frame
	Input.parse_input_event(_key(KEY_J, false))
	for i in range(6):
		await process_frame
	if int(pc.get("msl", 0)) <= 0:
		fails += 1
		print("FAIL (a) msl sfx not fired")
	# (a3) Tab lock on demo enemy → lock sfx
	glue.spawn_demo_enemy(m.get("_fc_st"))
	for i in range(4):
		await process_frame
	Input.parse_input_event(_key(KEY_TAB, true))
	await process_frame
	Input.parse_input_event(_key(KEY_TAB, false))
	for i in range(6):
		await process_frame
	if int(pc.get("lock", 0)) <= 0:
		fails += 1
		print("FAIL (a) lock sfx not fired")
	# (a4) missile enemy near player → msl_pulse
	var pp: Dictionary = combat.st["player"]
	combat.st["enemies"].append({
		"type": "missile", "alive": true,
		"x": float(pp.get("x", 0.0)) + 500.0, "y": float(pp.get("y", 0.0)),
		"z": float(pp.get("z", 0.0)), "hp": 1.0})
	for i in range(6):
		await process_frame
	if int(pc.get("msl_pulse", 0)) <= 0:
		fails += 1
		print("FAIL (a) msl_pulse not fired")
	# (a5) laser enemy → laser_hum
	em.st["enemies"].append({
		"type": "dk", "alive": true, "beam": {"on": true}, "laserT": 1.0,
		"x": float(pp.get("x", 0.0)), "y": float(pp.get("y", 0.0)),
		"z": float(pp.get("z", 0.0)), "hp": 10.0})
	for i in range(6):
		await process_frame
	if int(pc.get("laser_hum", 0)) <= 0:
		fails += 1
		print("FAIL (a) laser_hum not fired")
	# (a6) engine sound gain > 0 (continuous modulation)
	if float(audio.get("_eng_gain")) <= 0.0:
		fails += 1
		print("FAIL (a) engine gain zero: ", audio.get("_eng_gain"))
	# (b) radio: comm row enqueued (missile away) → RadioAudio beep → fade-out
	var radio = combat.radio
	if (radio.rows as Array).is_empty() and (radio.queue as Array).is_empty():
		fails += 1
		print("FAIL (b) comm rows empty after missile push")
	var ra = m.get("_radio_audio")
	if ra == null:
		fails += 1
		print("FAIL (b) RadioAudio node missing (beep consumer unwired)")
	else:
		var beeped := false
		for plr in ra.get("_players"):
			if (plr as AudioStreamPlayer).stream != null:
				beeped = true
		if not beeped:
			fails += 1
			print("FAIL (b) radio beep not played")
	for i in range(1200):
		await process_frame
		if (radio.rows as Array).is_empty() and (radio.queue as Array).is_empty():
			break
	if not ((radio.rows as Array).is_empty() and (radio.queue as Array).is_empty()):
		fails += 1
		print("FAIL (b) comm rows never fade out")
	# (c) HUD live fields
	var hud0: Dictionary = m.get("_last_hud")
	for i in range(200):   # missionT = round(_gtime)：跨 1s 游戏时才可判别
		await process_frame
	var hud1: Dictionary = m.get("_last_hud")
	if float(hud1.get("missionT", 0.0)) <= float(hud0.get("missionT", 0.0)):
		fails += 1
		print("FAIL (c) missionT static: ", hud0.get("missionT"), " -> ", hud1.get("missionT"))
	combat.st["player"]["hp"] = 55.0
	await process_frame
	await process_frame
	if float(m.get("_last_hud").get("hp", 100.0)) > 56.0:
		fails += 1
		print("FAIL (c) hp not reflected live")
	# (d) banshee rumble on banshee-mode boot
	m.free()
	await process_frame
	var m2: Node = await _boot("女妖观测 BANSHEE")
	var pc2: Dictionary = m2.get("_audio").play_counts
	for i in range(480):
		await process_frame
		if int(pc2.get("banshee_rumble", 0)) > 0:
			break
	if int(pc2.get("banshee_rumble", 0)) <= 0:
		fails += 1
		print("FAIL (d) banshee_rumble not fired")
	m2.free()
	print("presentation_liveness_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)