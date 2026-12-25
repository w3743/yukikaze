# end_state_test.gd — 终态/完成/重启流 capstone（W-end）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/end_state_test.gd
# LIVE 路径：Button.pressed.emit + 直接驱动 combat st / mf_state 字段 + await process_frame。
# (a) recon 死亡 → gameover 计时 → end_game(false) → over 屏（任务失败）
# (b) faf 死亡 → 2s faf_respawn → 复活可玩（alive/hp/inv 重置，state playing）
# (c) mission 超时 → end_game(false,"timeout") → over 屏 result 含超时
# (d) 女妖全毁 → finish_banshee → mf score += 9000 + current 清空（不卡死）
# (e) over → 再次出击 RETRY → reload 携模式重启（recon 新鲜）；over → 返回 MENU → title
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const BansheeCls := preload("res://scripts/game/banshee.gd")

func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node
	for c in node.get_children():
		var r := _find_button(c, text)
		if r != null:
			return r
	return null

func _boot() -> Node:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	return main

func _new_main(prev: Node) -> Node:
	for i in range(10):
		await process_frame
		for c in root.get_children():
			if c is Node3D and c.name == "Main":
				var sc: Script = c.get_script()
				if sc != null and String(sc.resource_path) == "res://scripts/main.gd" and c != prev:
					return c
	return null

func _start(main: Node, btn_text: String) -> void:
	_find_button(main.get("_title"), btn_text).pressed.emit()
	for i in range(8):
		await process_frame

func _initialize() -> void:
	var fails := 0
	# --- (a) recon 死亡 → over ---
	var m1: Node = await _boot()
	await _start(m1, "雪风侦察模式（10000m+）")
	var mf: Dictionary = m1.get("_mf_state")
	var combat = m1.get("_combat")
	combat.st["player"]["shield"] = 0.0
	combat.st["player"]["hp"] = 0.0
	await process_frame
	await process_frame
	if float(mf.get("gameover_timer", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (a) gameover timer not armed: ", mf.get("gameover_timer"))
	for i in range(900):
		await process_frame
		if str(mf.get("state", "")) == "over":
			break
	if str(mf.get("state", "")) != "over":
		fails += 1
		print("FAIL (a) state=", mf.get("state"))
	var over: CanvasLayer = m1.get("_over_layer")
	if over == null or not over.visible:
		fails += 1
		print("FAIL (a) over layer hidden")
	if over != null and not (m1.get("_over_title") as Label).text.contains("任务失败"):
		fails += 1
		print("FAIL (a) over title=", (m1.get("_over_title") as Label).text)
	# --- (e) over → MENU → title ---
	_find_button(over, "返回 MENU").pressed.emit()
	var m2: Node = await _new_main(m1)
	if m2 == null:
		print("FAIL (e) no new main after menu")
		quit(1)
		return
	for i in range(4):
		await process_frame
	if str(m2.get("_phase")) != "title":
		fails += 1
		print("FAIL (e) phase=", m2.get("_phase"))
	# --- (c) mission 超时 → over ---
	await _start(m2, "雪风侦察模式（10000m+）")
	m2.get("_mf_state")["mission_t"] = 0.4
	for i in range(900):
		await process_frame
		if str(m2.get("_mf_state").get("state", "")) == "over":
			break
	if str(m2.get("_mf_state").get("state", "")) != "over":
		fails += 1
		print("FAIL (c) timeout state=", m2.get("_mf_state").get("state"))
	if not (m2.get("_over_result") as Label).text.contains("超时"):
		fails += 1
		print("FAIL (c) result missing timeout detail: ", (m2.get("_over_result") as Label).text)
	# --- (e2) over → RETRY → 携模式重启 ---
	_find_button(m2.get("_over_layer"), "再次出击 RETRY").pressed.emit()
	var m3: Node = await _new_main(m2)
	if m3 == null:
		print("FAIL (e2) no new main after retry")
		quit(1)
		return
	for i in range(10):
		await process_frame
	if str(m3.get("_phase")) != "game" or str(m3.get("_mf_state").get("mode", "")) != "recon":
		fails += 1
		print("FAIL (e2) retry restart: phase=", m3.get("_phase"),
				" mode=", m3.get("_mf_state").get("mode"))
	if float(m3.get("_combat").st["player"]["hp"]) != 100.0:
		fails += 1
		print("FAIL (e2) retry not fresh hp=", m3.get("_combat").st["player"]["hp"])
	# --- (b) faf 死亡 → respawn ---
	var ev_k := InputEventKey.new()
	ev_k.keycode = KEY_ESCAPE
	ev_k.physical_keycode = KEY_ESCAPE
	ev_k.pressed = true
	Input.parse_input_event(ev_k)
	await process_frame
	ev_k.pressed = false
	Input.parse_input_event(ev_k)
	await process_frame
	_find_button(m3.get("_pause_layer"), "主菜单").pressed.emit()
	var m4: Node = await _new_main(m3)
	if m4 == null:
		print("FAIL (b) no new main")
		quit(1)
		return
	await _start(m4, "FAF 空战模式（低空）")
	var mf4: Dictionary = m4.get("_mf_state")
	# 先飞离机场（否则复活点==出生点，relocate 不可判别）；
	# 位置权威家 = mf_state player.pos（FAF 律每帧重建 _fc_st pos，main 1507）
	var mfp: Vector3 = m4.get("_mf_state")["player"]["pos"]
	m4.get("_mf_state")["player"]["pos"] = mfp + Vector3(0.0, 0.0, 9000.0)
	for i in range(3):
		await process_frame
	var pos0: Vector3 = m4.get("_fc_st")["pos"]
	m4.get("_combat").st["player"]["shield"] = 0.0
	m4.get("_combat").st["player"]["hp"] = 0.0
	for i in range(900):
		await process_frame
		if float(m4.get("_combat").st["player"]["hp"]) == 100.0:
			break
	if str(mf4.get("state", "")) != "playing":
		fails += 1
		print("FAIL (b) faf death ended game: ", mf4.get("state"))
	var p4: Dictionary = m4.get("_combat").st["player"]
	if not bool(p4.get("alive", true)) or float(p4.get("hp", 0.0)) != 100.0:
		fails += 1
		print("FAIL (b) respawn not restored: alive=", p4.get("alive"), " hp=", p4.get("hp"))
	if Vector3(m4.get("_fc_st")["pos"]) == pos0:
		fails += 1
		print("FAIL (b) respawn did not relocate")
	# --- (d) 女妖完成 ---
	ev_k.pressed = true
	Input.parse_input_event(ev_k)
	await process_frame
	ev_k.pressed = false
	Input.parse_input_event(ev_k)
	await process_frame
	_find_button(m4.get("_pause_layer"), "主菜单").pressed.emit()
	var m5: Node = await _new_main(m4)
	if m5 == null:
		print("FAIL (d) no new main")
		quit(1)
		return
	await _start(m5, "女妖观测 BANSHEE")
	var glue5 = m5.get("_glue")
	var ban: Dictionary = {}
	for i in range(120):
		await process_frame
		if glue5 != null and glue5.banshee != null and not (glue5.banshee.current).is_empty():
			ban = glue5.banshee.current
			break
	if ban.is_empty():
		fails += 1
		print("FAIL (d) banshee never spawned")
	else:
		var score0: int = int(m5.get("_mf_state").get("score", 0))
		# 伤害路径驱动（_check_finish_trigger 仅在 apply_part_damage 内调用）
		var p0: Dictionary = ban["parts"][0]
		var ppos := Vector3(
			float(ban["x"]) + float(p0["ox"]) * BansheeCls.PART_SCALE,
			float(ban["y"]) + float(p0["oy"]) * BansheeCls.PART_SCALE,
			float(ban["z"]) + float(p0["oz"]) * BansheeCls.PART_SCALE)
		for i in range(6):
			glue5.banshee.apply_part_damage(ppos, 20000.0)
			await process_frame
			if (glue5.banshee.current).is_empty():
				break
		for i in range(1200):
			await process_frame
			if (glue5.banshee.current).is_empty():
				break
		if not (glue5.banshee.current).is_empty():
			fails += 1
			print("FAIL (d) banshee stuck not finished")
		if int(m5.get("_mf_state").get("score", 0)) - score0 < 9000:
			fails += 1
			print("FAIL (d) finish score not applied: ",
					int(m5.get("_mf_state").get("score", 0)) - score0)
	m5.free()
	print("end_state_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)