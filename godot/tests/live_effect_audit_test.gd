# live_effect_audit_test.gd — 全子系统实战效果链审计（W-effect-audit）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/live_effect_audit_test.gd
# 实例化（f67f4a1）/驱动（f67f4a1+c0617b7）已覆盖；本测试验证效果层：
# (p) pod_scan：吊舱锥内敌机 → scan 累积 → confirm → score/scanDone/comm（_shot_path 防 quit）
# (u) anomaly/tutorial：tutorial_arm/tick → tut_target 序列或教程 comm
# (f) jet_flame：加力下 _flame_p thr 高于无加力基线
# (s) facilities/SAM：jam 敌入阵地 → salvo fac_bullets → 敌 hp 降
# (t) touch：触屏开火区 press → p_bullets；左区 drag → 姿态变化
# (l) low_spec：YUKIKAZE_LOWSPEC=1 → content_scale 0.6 + terrain grid 65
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
	var m: Node = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	_find_button(m.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	var glue = m.get("_glue")
	var combat = m.get("_combat")
	var mf: Dictionary = m.get("_mf_state")
	# (p) pod scan confirm（_shot_path 置位防 live quit）
	m.set("_shot_path", "user://pod_confirm_probe.png")
	Input.parse_input_event(_key(KEY_V, true))
	await process_frame
	Input.parse_input_event(_key(KEY_V, false))
	await process_frame
	var pod = glue.pod
	if pod == null or not bool(pod.get("on")):
		fails += 1
		print("FAIL (p) pod not on")
	else:
		var pp: Dictionary = combat.st["player"]
		# pod ray ≈ fwd 绕右轴 -1.25 rad：敌置于该方向 3000 m
		var ray := Vector3(0.0, -0.949, -0.315)
		combat.st["enemies"].append({
			"alive": true, "type": "delta", "ai": "patrol", "hp": 30.0,
			"x": float(pp.get("x", 0.0)) + ray.x * 3000.0,
			"y": float(pp.get("y", 0.0)) + ray.y * 3000.0,
			"z": float(pp.get("z", 0.0)) + ray.z * 3000.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "dying": 0.0, "special": false,
			"id": 901})
		var score0: int = int(mf.get("score", 0))
		var confirmed := false
		var ep: Vector3 = Vector3(float(pp.get("x", 0.0)), float(pp.get("y", 0.0)),
				float(pp.get("z", 0.0))) + ray * 3000.0
		for i in range(600):
			var dvec: Vector3 = (ep - Vector3(float(pp.get("x", 0.0)), float(pp.get("y", 0.0)),
					float(pp.get("z", 0.0)))).normalized()
			pod.set("pitch", asin(clampf(dvec.y, -1.0, 1.0)))
			pod.set("yaw", atan2(dvec.x, dvec.z) - PI)
			await process_frame
			if int(mf.get("score", 0)) > score0:
				confirmed = true
				break
		if not confirmed:
			fails += 1
			print("FAIL (p) pod scan never confirmed: scan_t=", pod.get("scan_t"))
		else:
			await process_frame
			var hud: Dictionary = m.get("_last_hud")
			if int(hud.get("scanDone", 0)) <= 0:
				fails += 1
				print("FAIL (p) scanDone not reflected: ", hud.get("scanDone"))
	m.free()
	await process_frame
	# (u) tutorial 序列效果
	var m2: Node = MainScene.instantiate()
	root.add_child(m2)
	await process_frame
	await process_frame
	_find_button(m2.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	var tut_seen := false
	for i in range(120):
		await process_frame
		for t_v in m2.get("_combat").st.get("texts", []):
			if str((t_v as Dictionary).get("str", "")).contains("教学"):
				tut_seen = true
				break
		if tut_seen:
			break
	if not tut_seen:
		fails += 1
		print("FAIL (u) tutorial texts never shown")
	m2.free()
	await process_frame
	# (f) jet flame 加力效果
	var m3: Node = MainScene.instantiate()
	root.add_child(m3)
	await process_frame
	await process_frame
	_find_button(m3.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	for i in range(60):
		await process_frame
	var thr0: float = float((m3.get("_flame_p") as Dictionary).get("thr", 0.0))
	Input.parse_input_event(_key(KEY_SHIFT, true))
	for i in range(90):
		await process_frame
	var thr1: float = float((m3.get("_flame_p") as Dictionary).get("thr", 0.0))
	Input.parse_input_event(_key(KEY_SHIFT, false))
	if thr1 <= thr0 + 0.1:
		fails += 1
		print("FAIL (f) flame thr not ab-responsive: ", thr0, " -> ", thr1)
	m3.free()
	await process_frame
	# (s) SAM 阵地防御：jam 敌入阵地 → salvo → hp 降
	var m4: Node = MainScene.instantiate()
	root.add_child(m4)
	await process_frame
	await process_frame
	_find_button(m4.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	var sam: Array = m4.get("_glue").sam_sites
	if sam.is_empty():
		fails += 1
		print("FAIL (s) no sam sites")
	else:
		var s0: Dictionary = sam[0]
		var hp0 := 30.0
		m4.get("_combat").st["enemies"].append({
			"alive": true, "type": "delta", "ai": "jam", "hp": hp0,
			"x": float(s0["x"]) + 600.0, "y": float(s0["y"]) + 800.0, "z": float(s0["z"]),
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "dying": 0.0, "special": false})
		var saw_salvo := false
		var hp_dropped := false
		for i in range(400):
			await process_frame
			for sm_v in m4.get("_combat").st.get("missiles", []):
				if bool((sm_v as Dictionary).get("sam", false)):
					saw_salvo = true
					break
			var en: Array = m4.get("_combat").st["enemies"]
			if not en.is_empty():
				var e: Dictionary = en[en.size() - 1]
				if float(e.get("hp", hp0)) < hp0 or float(e.get("dying", 0.0)) > 0.0 \
						or not bool(e.get("alive", true)):
					hp_dropped = true
					break
		if not saw_salvo:
			fails += 1
			print("FAIL (s) sam salvo never spawned")
		if not hp_dropped:
			fails += 1
			print("FAIL (s) sam salvo never damaged jam enemy")
	m4.free()
	await process_frame
	# (t) touch 开火 + drag 姿态
	var m5: Node = MainScene.instantiate()
	root.add_child(m5)
	await process_frame
	await process_frame
	_find_button(m5.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	var vw := m5.get_viewport().get_visible_rect().size.x
	var vh := m5.get_viewport().get_visible_rect().size.y
	var b0: int = (m5.get("_combat").st["p_bullets"] as Array).size()
	var st_ev := InputEventScreenTouch.new()
	st_ev.index = 0
	st_ev.pressed = true
	st_ev.position = Vector2(vw * 0.8, vh * 0.5)
	Input.parse_input_event(st_ev)
	for i in range(12):
		await process_frame
	var b1: int = (m5.get("_combat").st["p_bullets"] as Array).size()
	if b1 <= b0:
		fails += 1
		print("FAIL (t) touch fire: ", b0, " -> ", b1)
	var st_up := InputEventScreenTouch.new()
	st_up.index = 0
	st_up.pressed = false
	st_up.position = Vector2(vw * 0.8, vh * 0.5)
	Input.parse_input_event(st_up)
	var q0: Quaternion = m5.get("_fc_st")["quat"]
	var st_dn := InputEventScreenTouch.new()
	st_dn.index = 1
	st_dn.pressed = true
	st_dn.position = Vector2(vw * 0.2, vh * 0.5)
	Input.parse_input_event(st_dn)
	await process_frame
	var sd := InputEventScreenDrag.new()
	sd.index = 1
	sd.position = Vector2(vw * 0.2, vh * 0.5 - 20.0)   # headless 视口 64x64：delta 需 ≥8px 死区
	sd.relative = Vector2(0.0, -60.0)
	Input.parse_input_event(sd)
	for i in range(12):
		await process_frame
	if m5.get("_fc_st")["quat"] == q0:
		fails += 1
		print("FAIL (t) touch drag no attitude change")
	m5.free()
	await process_frame
	# (l) low_spec 配置效果
	OS.set_environment("YUKIKAZE_LOWSPEC", "1")
	var m6: Node = MainScene.instantiate()
	root.add_child(m6)
	await process_frame
	await process_frame
	var csf: float = m6.get_viewport().get_content_scale_factor()
	var grid: int = int(m6.get("_grid_n"))
	OS.set_environment("YUKIKAZE_LOWSPEC", "")
	if absf(csf - 0.6) > 0.01 or grid != 65:
		fails += 1
		print("FAIL (l) low spec: csf=", csf, " grid=", grid)
	m6.free()
	print("live_effect_audit_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)