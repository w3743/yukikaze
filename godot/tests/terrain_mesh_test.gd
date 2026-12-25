# terrain_mesh_test.gd — 缺口 2：地形视觉网格完整性（W-gap2）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/terrain_mesh_test.gd
# 断言 build_terrain_mesh 生成公式（terrain_visual.gd 181-215）：
#   (a) 非索引三角形顶点数 == 6·grid_n²（2 tri/cell × 3 顶点）
#   (b) color/uv 数组长度同 pos（逐面属性完整）
#   (c) 多 grid_n（3/17/65）公式一致 + 低配网格 65 可构建
#   (d) 顶点 y 含地形高度（非全零 bbox）
# 退出码：全过 0，否则 1。
extends SceneTree

const TV := preload("res://scripts/visual/terrain_visual.gd")

func _initialize() -> void:
	var fails := 0
	for n in [3, 17, 65]:
		var mesh: ArrayMesh = TV.build_terrain_mesh(int(n), 42000.0)
		if mesh.get_surface_count() < 1:
			fails += 1
			print("FAIL (a) n=", n, " no surface")
			continue
		var plen: int = mesh.surface_get_array_len(0)
		var expect := 6 * int(n) * int(n)
		if plen != expect:
			fails += 1
			print("FAIL (a) n=", n, " verts=", plen, " expect=", expect)
		var arr0: Array = mesh.surface_get_arrays(0)
		var col: Array = arr0[3]
		var uv: Array = arr0[4]
		if col.size() != plen or uv.size() != plen:
			fails += 1
			print("FAIL (b) n=", n, " col=", col.size(), " uv=", uv.size())
	# (d) 高度非全零
	var mesh2: ArrayMesh = TV.build_terrain_mesh(9, 42000.0)
	var arr: Array = mesh2.surface_get_arrays(0)
	var pos: Array = arr[0]
	var nonzero := false
	for i in range(0, pos.size(), 7):
		var v: Vector3 = pos[i]
		if absf(v.y) > 1.0:
			nonzero = true
			break
	if not nonzero:
		fails += 1
		print("FAIL (d) all heights zero")
	print("terrain_mesh_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)