# dual_holder_test.gd — 双持有者/写覆盖审计断言（W-dual）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/dual_holder_test.gd
# 断言类别：写 X 持有者后，X 每帧自 Y 重建 → 写是否存活跨帧边界。
# (1) faf 回绕平移：mf player.pos（权威）与 _fc_st（每帧自 mf 重建）双持有者一致且
#     平移存活（修复前 glue 只平移 flight_st → 次帧被 mf 重建覆盖丢弃）
# (2) recon 回绕平移：_fc_st 权威 + combat st player 镜像随移（一致性）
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
	# --- (1) faf：回绕后双持有者一致 + 平移存活 ---
	var m: Node = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	_find_button(m.get("_title"), "FAF 空战模式（低空）").pressed.emit()
	for i in range(8):
		await process_frame
	var mf: Dictionary = m.get("_mf_state")
	var mp: Vector3 = mf["player"]["pos"]
	mf["player"]["pos"] = Vector3(mp.x + 25000.0, mp.y, mp.z)
	for i in range(30):
		await process_frame
		if float(mf["player"]["pos"].x) < 0.0:
			break
	var mfx: float = float(mf["player"]["pos"].x)
	var fctx: float = float(m.get("_fc_st")["pos"].x)
	if mfx > 0.0:
		fails += 1
		print("FAIL (1) faf wrap shift discarded on mf holder: x=", mfx)
	if absf(mfx - fctx) > 1.0:
		fails += 1
		print("FAIL (1) faf holders diverge: mf=", mfx, " fc=", fctx)
	# 跨帧持久性：再等 5 帧，双持有者仍一致且仍为平移后值
	for i in range(5):
		await process_frame
	if absf(float(mf["player"]["pos"].x) - float(m.get("_fc_st")["pos"].x)) > 1.0:
		fails += 1
		print("FAIL (1) faf holders diverge after frames")
	m.free()
	await process_frame
	# --- (2) recon：_fc_st 权威 + combat 镜像随移 ---
	var m2: Node = MainScene.instantiate()
	root.add_child(m2)
	await process_frame
	await process_frame
	_find_button(m2.get("_title"), "雪风侦察模式（10000m+）").pressed.emit()
	for i in range(8):
		await process_frame
	var fc: Dictionary = m2.get("_fc_st")
	var pos2: Vector3 = fc["pos"]
	fc["pos"] = Vector3(pos2.x + 25000.0, pos2.y, pos2.z)
	for i in range(30):
		await process_frame
		if float(fc["pos"].x) < 0.0:
			break
	var fctx2: float = float(fc["pos"].x)
	var mir2: float = float(m2.get("_combat").st["player"]["x"])
	if fctx2 > 0.0:
		fails += 1
		print("FAIL (2) recon wrap shift not applied: x=", fctx2)
	if absf(fctx2 - mir2) > 1.0:
		fails += 1
		print("FAIL (2) recon mirror stale: fc=", fctx2, " mirror=", mir2)
	m2.free()
	print("dual_holder_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)