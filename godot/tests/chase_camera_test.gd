# chase_camera_test.gd — 缺口 1：ChaseCamera 跟随律固定 dt 收敛断言（W-gap1）。运行：
#   C:/pinoeer/tools/godot/godot_console.exe --headless \
#     --path C:/pinoeer/自制游戏-wt/godot \
#     --script res://tests/chase_camera_test.gd
# 镜像上游 updateCamera recon 追尾分支（index.html 10244-10321 / 11043）。
# (a) 收敛：静止目标 → position 指数滞后（k=dt/lag）收敛到 target 容差内
# (b) 稳定：收敛后再跑 → 位置无漂移（<1e-3）
# (c) 跟动：匀速目标 → 稳态滞后有界且不发散（帧 200 vs 400 误差比 ≈1）
# (d) 朝向：basis*(0,0,-1) 指向 look_target（dot > 0.999）
# (e) FOV：landscape → fov 平滑趋近 67（+5），死区律不抖动
# 退出码：全过 0，否则 1。
extends SceneTree

const Chase := preload("res://scripts/camera/chase_camera.gd")

func _st(pos: Vector3, quat: Quaternion, over: Dictionary = {}) -> Dictionary:
	var st := {
		"pos": pos, "quat": quat, "ab": false, "boost_t": 0.0, "shake": 0.0,
		"landscape": false, "huges": [],
	}
	for k in over.keys():
		st[k] = over[k]
	return st

func _initialize() -> void:
	var fails := 0
	var dt := 1.0 / 60.0
	var q := Quaternion.IDENTITY
	var f := Vector3(0.0, 0.0, -1.0)
	# (a)+(b) 静止目标收敛 + 无漂移
	var cam := Chase.new()
	cam.position = Vector3(0.0, 0.0, 0.0)
	var target := Vector3(1000.0, 930.0, 0.0) - f * 90.0 + Vector3(0.0, 26.0, 0.0)
	for i in range(200):
		cam.update(dt, _st(Vector3(1000.0, 930.0, 0.0), q))
	var err_a: float = cam.position.distance_to(target)
	if err_a > 1.0:
		fails += 1
		print("FAIL (a) chase not converged: err=", err_a)
	var p1: Vector3 = cam.position
	for i in range(120):
		cam.update(dt, _st(Vector3(1000.0, 930.0, 0.0), q))
	var drift: float = cam.position.distance_to(p1)
	if drift > 1e-3:
		fails += 1
		print("FAIL (b) chase drift: ", drift)
	# (c) 匀速目标稳态滞后有界
	var cam2 := Chase.new()
	var vel := Vector3(0.0, 0.0, -300.0)
	var pos := Vector3(0.0, 930.0, 0.0)
	var errs := []
	for i in range(420):
		pos = pos + vel * dt
		var outd: Dictionary = cam2.update(dt, _st(pos, q))
		var tgt := pos - f * 90.0 + Vector3(0.0, 26.0, 0.0)
		errs.append(Vector2(outd.position.x - tgt.x, outd.position.z - tgt.z).length())
	var e200: float = float(errs[200])
	var e400: float = float(errs[400])
	if e200 > 60.0:
		fails += 1
		print("FAIL (c) steady lag too large: ", e200)
	if absf(e400 - e200) > 1.0:
		fails += 1
		print("FAIL (c) steady lag not stable: ", e200, " -> ", e400)
	# (d) 朝向
	var cam3 := Chase.new()
	var outd3: Dictionary = cam3.update(dt, _st(Vector3(0.0, 930.0, 0.0), q))
	var lt: Vector3 = outd3.look_target
	var bk: Vector3 = outd3.basis * Vector3(0.0, 0.0, -1.0)
	var dotd: float = bk.dot((lt - outd3.position).normalized())
	if dotd < 0.999:
		fails += 1
		print("FAIL (d) basis vs look_target dot=", dotd)
	# (e) FOV landscape 平滑
	var cam4 := Chase.new()
	var fovs := []
	for i in range(200):
		var o4: Dictionary = cam4.update(dt, _st(Vector3(0.0, 930.0, 0.0), q,
				{"landscape": true}))
		fovs.append(float(o4.fov))
	if fovs[0] >= 67.0 or float(fovs[199]) < 66.5:
		fails += 1
		print("FAIL (e) fov landscape: ", fovs[0], " -> ", fovs[199])
	print("chase_camera_test ", "PASS" if fails == 0 else "FAIL ", fails)
	quit(fails)