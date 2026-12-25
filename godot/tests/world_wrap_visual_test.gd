# world_wrap_visual_test.gd — 缺口 4：回绕视觉再注册随移（W-gap4）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/world_wrap_visual_test.gd
# 断言：register_visual 注册的视觉节点（云海/设施）在 world_shifted 事件时
# global_position 随移 ±T_L（glue 361-364），与 flight/mf 持有者平移一致。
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

func _initialize() -> void:
	var fails := 0
	var m: Node = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	_find_button(m.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(10):
		await process_frame
	var glue = m.get("_glue")
	var visuals: Array = glue.wrap_visuals
	if visuals.is_empty():
		fails += 1
		print("FAIL: no registered wrap visuals")
		m.free()
		quit(fails)
		return
	var before := []
	for v in visuals:
		before.append((v as Node3D).global_position)
	# 传送玩家越界（|x|>24000）触发回绕（dx=-48000）
	m.get("_fc_st")["pos"] = Vector3(25000.0,
		float(m.get("_fc_st")["pos"].y),
		float(m.get("_fc_st")["pos"].z))
	var shifted := false
	var dx_obs := 0.0
	for i in range(120):
		await process_frame
		var v0: Node3D = visuals[0]
		var d: float = float((v0.global_position.x - before[0].x))
		if absf(d) > 1000.0:
			shifted = true
			dx_obs = d
			break
	if not shifted:
		fails += 1
		print("FAIL: wrap visuals not shifted")
	elif absf(dx_obs - (-48000.0)) > 1.0:
		fails += 1
		print("FAIL: shift dx=", dx_obs, " expect -48000")
	else:
		# 全体注册节点同移
		for i in range(visuals.size()):
			var v: Node3D = visuals[i]
			var d: float = float(v.global_position.x - before[i].x)
			if absf(d - dx_obs) > 1.0:
				fails += 1
				print("FAIL: visual ", i, " shifted differently: ", d)
				break
	m.free()
	print("world_wrap_visual_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)