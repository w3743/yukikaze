# ciws_env_effect_test.gd — 三子系统功能效果断言（W-sub-effect）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/ciws_env_effect_test.gd
# LIVE 驱动真实 update loop：
# (d) CIWS 拦截：hostile 导弹入射程 → 炮塔齐射 → 导弹被摧毁（alive false）+ ciws_bullets 出现
# (e) 道路走廊：interf>0 → combat st env_interf 写者活 + lock_t 增速减速（vs 走廊外）+
#     mf link.jammed
# (f) EMP 周期触发（radio warn）+ HUD _display 携带并绘制 interf（上屏链）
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
	# (d) CIWS intercept
	var ciws: Array = glue.ciws_ents
	if ciws.is_empty():
		fails += 1
		print("FAIL (d) no ciws ents")
	else:
		var c0: Dictionary = ciws[0]
		var msl := {
			"alive": true, "hostile": true,
			"x": float(c0["x"]) + 1200.0, "y": float(c0["y"]) + 300.0, "z": float(c0["z"]),
			"vx": -400.0, "vy": 0.0, "vz": 0.0, "t": 0.0, "life": 6.0, "r": 20.0,
		}
		combat.st["missiles"].append(msl)
		var saw_bullets := false
		var intercepted := false
		for i in range(500):
			await process_frame
			if not (combat.st.get("ciws_bullets", []) as Array).is_empty():
				saw_bullets = true
			if not bool(msl.get("alive", true)):
				intercepted = true
				break
		if not saw_bullets:
			fails += 1
			print("FAIL (d) ciws never fired bullets")
		if not intercepted:
			fails += 1
			print("FAIL (d) missile never intercepted")
	# (e) corridor lock slow-down + link jammed
	var y0: float = float(m.get("_fc_st")["pos"].y)
	m.get("_fc_st")["pos"] = Vector3(0.0, y0, 0.0)
	for i in range(20):
		await process_frame
	var env_if: float = float(combat.st.get("env_interf", 0.0))
	if env_if <= 0.5:
		fails += 1
		print("FAIL (e) env_interf not written: ", env_if)
	var lj: bool = bool((mf.get("link", {}) as Dictionary).get("jammed", false))
	if not lj:
		fails += 1
		print("FAIL (e) link not jammed in corridor")
	combat.st["enemies"].append({
		"alive": true, "type": "delta", "ai": "patrol", "hp": 30.0,
		"x": 0.0, "y": y0, "z": -2000.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"dying": 0.0, "special": false})
	Input.parse_input_event(_key(KEY_TAB, true))
	await process_frame
	Input.parse_input_event(_key(KEY_TAB, false))
	await process_frame
	var lt0: float = float(combat.st.get("lock_t", 0.0))
	for i in range(40):
		await process_frame
	var d_in: float = float(combat.st.get("lock_t", 0.0)) - lt0
	m.get("_fc_st")["pos"] = Vector3(20000.0, y0, 0.0)
	for i in range(20):
		await process_frame
	combat.st["enemies"].append({
		"alive": true, "type": "delta", "ai": "patrol", "hp": 30.0,
		"x": 20000.0, "y": y0, "z": -2000.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"dying": 0.0, "special": false})
	Input.parse_input_event(_key(KEY_TAB, true))
	await process_frame
	Input.parse_input_event(_key(KEY_TAB, false))
	await process_frame
	var lt1: float = float(combat.st.get("lock_t", 0.0))
	for i in range(40):
		await process_frame
	var d_out: float = float(combat.st.get("lock_t", 0.0)) - lt1
	if not (d_in > 0.0 and d_out > 0.0 and d_in < d_out * 0.8):
		fails += 1
		print("FAIL (e) lock slow-down: in=", d_in, " out=", d_out)
	# (f) EMP cycle + HUD display chain
	var es: Dictionary = m.get("_env_state")
	(es.get("env_i", {}) as Dictionary)["emp_cd"] = 0.5
	var emp_fired := false
	for i in range(400):
		await process_frame
		if float((es.get("env_i", {}) as Dictionary).get("emp", 0.0)) > 0.0:
			emp_fired = true
			break
	if not emp_fired:
		fails += 1
		print("FAIL (f) EMP cycle never fired")
	m.get("_fc_st")["pos"] = Vector3(0.0, y0, 0.0)
	for i in range(30):
		await process_frame
	var disp: Dictionary = m.get("_hud").get("_display")
	if disp == null or not disp.has("interf") or float(disp.get("interf", 0.0)) <= 0.25:
		fails += 1
		print("FAIL (f) HUD display missing/low interf: ",
				disp.get("interf") if disp != null else "no-display")
	m.free()
	print("ciws_env_effect_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)