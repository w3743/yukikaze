# link_state_test.gd — 数据链/中继/JAM ewar 状态机活体断言（W-link-state）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/link_state_test.gd
# 此前未移植 → mf link/up_state/data_lost/jam_glitch/relay 无活写者。
# (1) 近 AWACS + pod 缓冲 → DIRECT/AWACS + up_state uploading + 缓冲消耗
# (2) lost_t>10 → combat st link_penalty true（spawn_system 1193 消费）
# (3) 近 B4 + 中继舰 2000 → RELAY → relay_t≥1.4 后 node B4 + relay.dist>0
# (4) JAM 敌近距 → jam_glitch 周期触发
# (5) siege_cd 归零 → 围攻 spawn ×2 + 警告 comm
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
	var mf: Dictionary = m.get("_mf_state")
	var combat = m.get("_combat")
	var aw: Variant = (mf.get("link_nodes", {}) as Dictionary).get("awacs", null)
	var l: Dictionary = mf.get("link", {})
	if aw == null:
		fails += 1
		print("FAIL (1)(2)(3) setup: no awacs node mirrored (pre-fix main lacks mirror)")
	# (1) RELAY + upload：d_awacs≤2600 且 d_b4≤600（b4 随动）→ RELAY → relay_t≥1.4
	# → node B4 → up_rate 12 消耗缓冲（上游 7793/7805-7810）
	if aw == null:
		glue.pod.data_buf = 0.0
	else:
		glue.pod.data_buf = 50.0
	var apos := Vector3(0.0, 10500.0, 0.0)
	if aw != null:
		apos = Vector3(aw.x + 2000.0, aw.y, aw.z + 1000.0)
	m.get("_fc_st")["pos"] = apos
	var up_seen := false
	var consumed := false
	for i in range(500):
		await process_frame
		if str(mf.get("up_state", "")) == "uploading":
			up_seen = true
		if float(glue.pod.data_buf) < 50.0:
			consumed = true
			break
	if str(l.get("state", "")) != "RELAY" or str(l.get("node", "")) != "B4":
		fails += 1
		print("FAIL (1) relay node/state: ", l.get("state"), " ", l.get("node"))
	if not up_seen:
		fails += 1
		print("FAIL (1) up_state never uploading: ", mf.get("up_state"))
	if not consumed:
		fails += 1
		print("FAIL (1) buffer not consumed: ", glue.pod.data_buf)
	# (2) penalty
	m.get("_fc_st")["pos"] = Vector3(20000.0, float(m.get("_fc_st")["pos"].y), 20000.0)
	l["lost_t"] = 10.5 if aw != null else 0.0
	for i in range(4):
		await process_frame
	if not bool(combat.st.get("link_penalty", false)):
		fails += 1
		print("FAIL (2) link_penalty false: ", combat.st.get("link_penalty"))
	# (3) RELAY → node B4
	var b4p: Variant = (mf.get("link_nodes", {}) as Dictionary).get("b4", null)
	if aw != null and b4p == null:
		fails += 1
		print("FAIL (3) setup: no b4 node mirrored")
	if aw != null and b4p != null:
		m.get("_fc_st")["pos"] = Vector3(b4p.x, b4p.y, b4p.z)
		mf["bg_banshee"] = {
			"x": float(b4p.x), "y": float(b4p.y), "z": float(b4p.z) + 2000.0, "alive": true}
		for i in range(400):
			await process_frame
			if str(l.get("node", "")) == "B4":
				break
		if str(l.get("node", "")) != "B4" or str(l.get("state", "")) != "RELAY":
			fails += 1
			print("FAIL (3) relay node/state: ", l.get("node"), " ", l.get("state"))
		if float((mf.get("relay", {}) as Dictionary).get("dist", 0.0)) <= 0.0:
			fails += 1
			print("FAIL (3) relay dist zero")
	# (4) jam ewar（cd 归零以立即可触发）
	mf["jam_interf_cd"] = 0.0
	var pp: Dictionary = combat.st["player"]
	combat.st["enemies"].append({
		"alive": true, "type": "delta", "ai": "jam", "hp": 30.0,
		"x": float(pp.get("x", 0.0)) + 1500.0, "y": float(pp.get("y", 0.0)),
		"z": float(pp.get("z", 0.0)), "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"dying": 0.0, "special": false})
	var glitch_seen := false
	for i in range(200):
		await process_frame
		if float(mf.get("jam_glitch", 0.0)) > 0.0:
			glitch_seen = true
			break
	if not glitch_seen:
		fails += 1
		print("FAIL (4) jam_glitch never fired")
	# (5) siege
	(mf.get("relay", {}) as Dictionary)["siege_cd"] = 0.1
	var jam_n0 := 0
	for e_v in combat.st["enemies"]:
		if str((e_v as Dictionary).get("ai", "")) == "jam":
			jam_n0 += 1
	var siege_seen := false
	for i in range(120):
		await process_frame
		var jn := 0
		for e_v in combat.st["enemies"]:
			if str((e_v as Dictionary).get("ai", "")) == "jam":
				jn += 1
		if jn >= jam_n0 + 2:
			siege_seen = true
			break
	if not siege_seen:
		fails += 1
		print("FAIL (5) siege spawn missing")
	m.free()
	print("link_state_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)