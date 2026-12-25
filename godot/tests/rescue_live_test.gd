# rescue_live_test.gd — 缺口 5：救援 live 周期断言（W-gap5）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/rescue_live_test.gd
# (a) R 键 live 臂起 → combat st rescue_t > 0
# (b) 逐帧递减至跨零 → rescue_end comm（上游 5895）
# (c) 已知限制探针：tick_rescue 的 assist_rate 生成 > 0，但 main 仅消费 rescue_end
#     （assist_rate 丢弃 → 救援期飞控辅助未接线；tests-only 单元不修，记录在案）
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const Env := preload("res://scripts/game/env_events.gd")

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
	for i in range(10):
		await process_frame
	var combat = m.get("_combat")
	Input.parse_input_event(_key(KEY_R, true))
	await process_frame
	Input.parse_input_event(_key(KEY_R, false))
	await process_frame
	if float(combat.st.get("rescue_t", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (a) rescue not armed: ", combat.st.get("rescue_t"))
	# (c) 函数级 assist_rate 生成（已知限制探针）
	var st2 := {"player": {"x": 0.0, "y": 0.0, "z": 0.0}, "rescue_t": 1.0}
	var ev: Dictionary = Env.tick_rescue(st2, 0.1)
	if float(ev.get("assist_rate", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (c) assist_rate not generated: ", ev.get("assist_rate"))
	# (b) 跨零 rescue_end comm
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
	m.free()
	print("rescue_live_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)