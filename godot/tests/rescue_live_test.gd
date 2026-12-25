# rescue_live_test.gd — 缺口 5：救援 live 周期 + assist_rate 接线断言（W-gap5）。
# 运行：C:/pinoeer/tools/godot/godot_console.exe --headless \
#   --path C:/pinoeer/自制游戏-wt/godot --script res://tests/rescue_live_test.gd
# (a) R 键 live 臂起 → combat st rescue_t > 0
# (b) live 差分：救援期 pitch 误差衰减显著快于救援结束后基线
#     （上游 5895：rescueT>0 独立于 FL.assist 调 assistLevel(4.0·dt)；
#      此前移植折进 assist bool 2.2·dt，专用稳定化缺失 → main 已接线）
# (c) 逐帧递减至跨零 → rescue_end comm（上游 5895）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const Env := preload("res://scripts/game/env_events.gd")
const FC := preload("res://scripts/flight/flight_control.gd")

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

func _pitch_err(st: Dictionary) -> float:
	var f: Vector3 = FC._forward(st["quat"])
	var fl := sqrt(f.x * f.x + f.z * f.z)
	if fl <= 0.15:
		return 1.5708
	return atan2(f.y, fl)

func _initialize() -> void:
	var fails := 0
	var m: Node = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	_find_button(m.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(10):
		await process_frame
	var combat = m.get("_combat")
	var fc_st: Dictionary = m.get("_fc_st")
	Input.parse_input_event(_key(KEY_R, true))
	await process_frame
	Input.parse_input_event(_key(KEY_R, false))
	await process_frame
	if float(combat.st.get("rescue_t", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (a) rescue not armed: ", combat.st.get("rescue_t"))
	# (c 函数级) assist_rate 生成
	var st2 := {"player": {"x": 0.0, "y": 0.0, "z": 0.0}, "rescue_t": 1.0}
	var ev: Dictionary = Env.tick_rescue(st2, 0.1)
	if float(ev.get("assist_rate", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (c) assist_rate not generated: ", ev.get("assist_rate"))
	# (b0) 接线敏感断言：单帧衰减率须达中间速率（4.0·dt 接线 vs 仅 bool 2.2·dt）
	fc_st["quat"] = Quaternion(Vector3(1, 0, 0), 0.35)
	var err0 := _pitch_err(fc_st)
	var t0 := Time.get_ticks_usec()
	await process_frame
	var d := (Time.get_ticks_usec() - t0) / 1e6
	var err1 := _pitch_err(fc_st)
	var ratio := err1 / err0 if err0 > 1e-6 else 1.0
	if d > 0.1:
		print("NOTE (b0) skipped: frame delta ", d, " > 0.1 (rate cap regime)")
	elif ratio <= 1.0 - 4.5 * d or ratio >= 1.0 - 3.5 * d:
		# 带宽断言：衰减率须 ≈ 4.0·dt（上游 6728 独立路径）；
		# 过低 = 双重施加（bool 2.2 + 4.0 = 6.2），过高 = 未接线（仅 0 或 2.2）。
		fails += 1
		print("FAIL (b0) wiring rate: ratio=", ratio, " d=", d,
			" band=(", 1.0 - 4.5 * d, ",", 1.0 - 3.5 * d, ")")
	# (b) 差分 phase 1：救援期内 pitch 0.35 → 60 帧衰减
	for i in range(59):
		await process_frame
	var err_with := _pitch_err(fc_st)
	# (b/c) 等救援跨零 → rescue_end comm
	var comm_seen := false
	for i in range(400):
		await process_frame
		for r_v in combat.radio.rows:
			if str((r_v as Dictionary).get("text", "")).contains("救援结束"):
				comm_seen = true
				break
		if comm_seen:
			break
	if not comm_seen:
		fails += 1
		print("FAIL (b) rescue_end comm missing")
	# (b) 差分 phase 2：救援结束后同初始 pitch → 60 帧基线
	if float(combat.st.get("rescue_t", 0.0)) > 0.0:
		fails += 1
		print("FAIL: rescue still armed in phase 2")
	else:
		fc_st["quat"] = Quaternion(Vector3(1, 0, 0), 0.35)
		for i in range(60):
			await process_frame
		var err_without := _pitch_err(fc_st)
		if err_with >= err_without * 0.7:
			fails += 1
			print("FAIL (b) decay differential: with=", err_with,
				" without=", err_without)
	m.free()
	print("rescue_live_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)