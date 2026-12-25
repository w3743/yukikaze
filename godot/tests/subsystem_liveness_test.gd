# subsystem_liveness_test.gd — 活路径实例化/注册审计断言（W-sub）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/subsystem_liveness_test.gd
# (a) CIWS：glue.init_ciws 注册非空 + combat st 同数组 + 活驱动（实体逐帧 mutation/ salvo）
# (b) env：update_env 活驱动 → 道路走廊 interf>0 反射入 _last_hud["env"]
# (c) 注册完整性证据组：audio/radio_audio/hud/overlay/ww/pod/banshee/fac_root/em/
#     combat/photo/tut/touch 均活（非 null）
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
	for i in range(8):
		await process_frame
	var glue = m.get("_glue")
	var combat = m.get("_combat")
	# (a) CIWS 注册 + 活驱动
	var ciws_v: Variant = glue.get("ciws_ents")
	var ciws: Array = ciws_v if ciws_v != null else []
	if ciws.is_empty():
		fails += 1
		print("FAIL (a) ciws_ents empty (init_ciws never called)")
	elif not ((combat.st.get("ciws_ents", []) as Array) == ciws):
		fails += 1
		print("FAIL (a) combat st ciws_ents not the live array")
	else:
		var ent0: Dictionary = ciws[0]
		var before := ent0.duplicate(true)
		combat.st["missiles"].append({
			"alive": true, "hostile": true,
			"x": float(ent0.get("x", 0.0)) + 800.0,
			"y": float(ent0.get("y", 0.0)) + 400.0,
			"z": float(ent0.get("z", 0.0)),
			"vx": 0.0, "vy": 0.0, "vz": 0.0, "t": 0.0, "life": 5.0})
		var salvo := false
		for i in range(60):
			await process_frame
			if not (combat.st.get("fac_bullets", []) as Array).is_empty():
				salvo = true
				break
		var mut := false
		for k in ent0.keys():
			var v0: Variant = before.get(k)
			var v1: Variant = ent0.get(k)
			if v0 is float or v0 is int:
				if float(v0) != float(v1):
					mut = true
					break
		if not (salvo or mut):
			fails += 1
			print("FAIL (a) ciws never driven (no salvo, no mutation)")
	# (b) env 活驱动 → hud env interf
	m.get("_fc_st")["pos"] = Vector3(0.0, float(m.get("_fc_st")["pos"].y), 0.0)
	for i in range(30):
		await process_frame
	var hud: Dictionary = m.get("_last_hud")
	if not hud.has("interf"):
		fails += 1
		print("FAIL (b) hud data missing interf field")
	elif float(hud.get("interf", 0.0)) <= 0.0:
		fails += 1
		print("FAIL (b) road interf zero (update_env never called): ", hud.get("interf"))
	# (c) 注册完整性证据组
	var names := {"audio": m.get("_audio"), "radio_audio": m.get("_radio_audio"),
		"hud": m.get("_hud"), "overlay": m.get("_overlay"), "glue": m.get("_glue"),
		"ww": glue.ww, "pod": glue.pod, "banshee": glue.banshee,
		"fac_root": m.get("_fac_root"), "em": m.get("_em"), "combat": m.get("_combat"),
		"photo": m.get("_photo"), "tut": m.get("_tut"), "touch": m.get("_touch")}
	for k in names.keys():
		if names[k] == null:
			fails += 1
			print("FAIL (c) subsystem null: ", k)
	m.free()
	print("subsystem_liveness_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)