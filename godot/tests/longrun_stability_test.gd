# longrun_stability_test.gd — 长时程稳定性 + 内存泄漏 capstone（W-capstone）。
# 运行：C:/pinoeer/tools/godot/godot_console.exe --headless --path <godot>
#       -s tests/longrun_stability_test.gd
# 每模式（recon/faf/banshee）以 Engine.time_scale=8 跑 ~6 min 游戏时间（~4700 帧），
# 周期注入活动（敌机/来袭导弹）保持池循环；逐模式监控：
#   (a) 实体池早/晚水位增长比 + 绝对帽（无无界增长）
#   (b) 节点数 + Godot 内存（Performance MEMORY_STATIC/DYNAMIC）稳定
#   (c) 真实帧时早/晚窗 p50/max 无随时间退化
#   (d) NaN/Inf 零（池+玩家+mf 标量）
#   (e) 状态机转移合法（playing/paused/over 边集）+ score 单调 + jam_adapt/interf 界内
#   (f) mission timeout → over 后同模式重开（over→playing 边）也计入合法转移
# 退出码：全过 0，否则 1。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const TIME_SCALE := 8.0
const FRAMES_PER_MODE := 4700
const SAMPLE_EVERY := 250
const POOL_CAP := { "enemies": 40, "missiles": 160, "p_bullets": 80,
	"e_bullets": 80, "fac_bullets": 80, "ciws_bullets": 200, "kill_marks": 60 }
const VALID_EDGES := { "playing": ["playing", "paused", "over"],
	"paused": ["paused", "playing", "over"], "over": ["over", "playing"] }

var seg: Array = []
var _fails := 0

func _init():
	call_deferred("_run")

func _fail(msg: String) -> void:
	_fails += 1
	print("FAIL ", msg)

func _node_count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _node_count(ch)
	return c

func _mem_bytes() -> int:
	return int(Performance.get_monitor(Performance.MEMORY_STATIC))

func _pools(st: Dictionary) -> Dictionary:
	var p := {}
	for k in POOL_CAP.keys():
		p[k] = (st.get(k, []) as Array).size()
	return p

func _nan_scan(st: Dictionary, mf: Dictionary) -> int:
	var n := 0
	for k in POOL_CAP.keys():
		for e_v in (st.get(k, []) as Array):
			var e: Dictionary = e_v
			for f in ["x", "y", "z", "hp", "dying", "t", "life"]:
				if e.has(f) and not is_finite(float(e.get(f, 0.0))):
					n += 1
	var pl: Dictionary = st.get("player", {})
	if not (is_finite(float(pl.get("hp", 0.0)))):
		n += 1
	for f in ["score", "mission_t", "jam_adapt"]:
		if mf.has(f) and not is_finite(float(mf.get(f, 0.0))):
			n += 1
	return n

func _p50(v: Array) -> float:
	var a := v.duplicate()
	a.sort()
	return float(a[a.size() / 2]) if not a.is_empty() else 0.0

func _run_mode(main: Node, mode: String) -> void:
	main._on_mode_start(mode, false)
	var g := 0
	while (main._glue == null or main._em == null) and g < 400:
		await process_frame
		g += 1
	var st: Dictionary = main._combat.st
	var base_nodes := _node_count(main)
	var early_mem := _mem_bytes()
	var early_ft: Array = []
	var late_ft: Array = []
	var early: Dictionary = {}
	var mid_pools: Dictionary = {}
	var late: Dictionary = {}
	var early_nodes := base_nodes
	var mid_nodes := -1
	var late_nodes := base_nodes
	var late_mem := early_mem
	var nan_total := 0
	var bad_transitions: Array = []
	var score_prev := int(main._mf_state.get("score", 0))
	var score_decreases := 0
	var bound_violations := 0
	var prev_state := str(main._mf_state.get("state", ""))
	var prev_tick := Time.get_ticks_usec()
	var restarts := 0
	Engine.time_scale = TIME_SCALE
	for frame in range(1, FRAMES_PER_MODE + 1):
		await process_frame
		var ft := float(Time.get_ticks_usec() - prev_tick)
		prev_tick = Time.get_ticks_usec()
		if frame <= 400:
			early_ft.append(ft)
		elif frame > FRAMES_PER_MODE - 400:
			late_ft.append(ft)
		# 周期注入：保持池循环（生成+回收）以暴露泄漏
		if frame % 300 == 0 and (st.get("enemies", []) as Array).size() < 8:
			var pp: Dictionary = st.get("player", {})
			st["enemies"].append({ "id": 7000 + frame, "alive": true, "dying": 0.0,
				"hp": 70.0, "x": float(pp.get("x", 0.0)) + 600.0,
				"y": float(pp.get("y", 0.0)), "z": float(pp.get("z", 0.0)),
				"spd": 280.0, "r": 30.0, "type": "delta", "ai": "jam", "t": 0.0 })
		if frame % 450 == 0 and (st.get("missiles", []) as Array).size() < 40:
			var pp2: Dictionary = st.get("player", {})
			st["missiles"].append({ "alive": true, "hostile": true,
				"x": float(pp2.get("x", 0.0)) + 900.0, "y": float(pp2.get("y", 0.0)) + 200.0,
				"z": float(pp2.get("z", 0.0)), "vx": -300.0, "vy": -100.0, "vz": 0.0,
				"t": 0.0, "life": 8.0, "r": 20.0 })
		if frame == 2000:
			main._mf_state["state"] = "paused"   # 暂停边注入（状态机长时程一致性）
		elif frame == 2100:
			main._mf_state["state"] = "playing"
		if frame % SAMPLE_EVERY == 0:
			var p := _pools(st)
			if frame <= 600:
				early = p
				early_nodes = _node_count(main)
				early_mem = _mem_bytes()
			if frame >= 2000 and frame <= 2800 and mid_nodes < 0:
				mid_nodes = late_nodes
				mid_pools = p
			late = p
			late_nodes = _node_count(main)
			late_mem = _mem_bytes()
			if frame >= 2000 and frame <= 2800 and mid_nodes < 0:
				mid_nodes = late_nodes
			nan_total += _nan_scan(st, main._mf_state)
			var cur_state := str(main._mf_state.get("state", ""))
			if cur_state != prev_state:
				var allowed: Array = VALID_EDGES.get(prev_state, [])
				if not (cur_state in allowed):
					bad_transitions.append("%s->%s@%d" % [prev_state, cur_state, frame])
				prev_state = cur_state
			if cur_state == "over":
				restarts += 1
				main._on_mode_start(mode, false)   # over 后同模式重开边
				prev_state = "playing"
				st = main._combat.st
				score_prev = int(main._mf_state.get("score", 0))
			var sc := int(main._mf_state.get("score", 0))
			if sc < score_prev:
				score_decreases += 1
			score_prev = sc
			if float(main._mf_state.get("jam_adapt", 0.0)) > 100.001:
				bound_violations += 1
			var ei: Dictionary = main._mf_state.get("env_i", {})
			if float(ei.get("interf", 0.0)) > 1.001 or float(ei.get("emp_cd", 0.0)) < -1.0:
				bound_violations += 1
	Engine.time_scale = 1.0
	# ---- 断言 ----
	if nan_total != 0:
		_fail("LR-%s NaN/Inf entities %d" % [mode, nan_total])
	if not bad_transitions.is_empty():
		_fail("LR-%s bad transitions %s" % [mode, str(bad_transitions.slice(0, 3))])
	if score_decreases != 0:
		_fail("LR-%s score decreases %d" % [mode, score_decreases])
	if bound_violations != 0:
		_fail("LR-%s bound violations %d" % [mode, bound_violations])
	# 池规则（作者硬化修订）：绝对帽 + 晚段对有界高水位（mid 或 early 基准 1.6×+24）；
	# 早窗为空的池（FAF 导弹中期才生成）不再被比率式误伤；线性泄漏 mid→late 不收敛 → 过帽或超基准。
	for k in POOL_CAP.keys():
		var e0: int = int(early.get(k, 0))
		var m1: int = int(mid_pools.get(k, -1))
		var l1: int = int(late.get(k, 0))
		var bounded := false
		if l1 <= int(POOL_CAP[k]):
			bounded = (m1 < 0 and l1 <= e0 * 1.6 + 24) or l1 <= m1 * 1.6 + 24 or l1 <= e0 * 1.6 + 24
		if not bounded:
			_fail("LR-%s pool %s grew early=%d mid=%d late=%d cap=%d" % [mode, k, e0, m1, l1, POOL_CAP[k]])
	# 节点增长语义（作者硬化修订）：逐帧增长率早段（frame 250→2400）vs 晚段（2400→4700）。
	# 真泄漏 = 晚段速率相对早段不衰减（≥0.75×，或早段零增长而晚段爬升）；
	# 池高水位 ramp = 速率衰减收敛 → 过。比率式旧断言对早窗采样时刻敏感（t45/t51 分歧根因）。
	if mid_nodes >= 0:
		var early_rate := float(mid_nodes - early_nodes) / 2150.0
		var late_rate := float(late_nodes - mid_nodes) / 2300.0
		if early_rate > 1e-6:
			if late_rate > 0.75 * early_rate:
				_fail("LR-%s node growth not plateauing early=%d mid=%d late=%d rates=%.4f/%.4f" %
						[mode, early_nodes, mid_nodes, late_nodes, early_rate, late_rate])
		elif late_rate > 0.02:
			_fail("LR-%s node growth appears late early=%d mid=%d late=%d" %
					[mode, early_nodes, mid_nodes, late_nodes])
	if late_nodes > base_nodes * 3 + 300:
		_fail("LR-%s node explosion %d vs base %d" % [mode, late_nodes, base_nodes])
	if late_mem > int(float(early_mem) * 1.4) + 30000000:
		_fail("LR-%s memory growth early=%d late=%d" % [mode, early_mem, late_mem])
	var e_p50 := _p50(early_ft)
	var l_p50 := _p50(late_ft)
	var l_max := 0.0
	for v in late_ft:
		l_max = maxf(l_max, float(v))
	if e_p50 > 0.0 and l_p50 > 2.5 * e_p50 + 3000.0:
		_fail("LR-%s frame-time degradation early_p50=%f late_p50=%f" % [mode, e_p50, l_p50])
	if l_max > 400000.0:
		_fail("LR-%s frame spike max=%f us" % [mode, l_max])
	seg.append({ "tag": "longrun_" + mode, "frames": FRAMES_PER_MODE,
		"restarts": restarts, "nan": nan_total,
		"pools_early": early, "pools_late": late,
		"nodes": late_nodes, "nodes_early": early_nodes, "nodes_mid": mid_nodes,
		"mem_late": late_mem,
		"ft_early_p50": e_p50, "ft_late_p50": l_p50, "ft_late_max": l_max,
		"bad_transitions": bad_transitions.size(), "score_decreases": score_decreases })

func _run() -> void:
	for mode in ["recon", "faf", "banshee"]:
		var main: Node = MainScene.instantiate()
		root.add_child(main)
		for i in 2:
			await process_frame
		await _run_mode(main, mode)
		main.queue_free()
		for i in 4:
			await process_frame
	var f := FileAccess.open("C:/Users/S3743/AppData/Local/Temp/yukikaze-godot-ref/longrun.json",
			FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(seg))
		f.close()
	print("LONGRUN_DONE fails=", _fails, " modes=", seg.size())
	if _fails != 0:
		print("LONGRUN_FAILS=", _fails)
	quit(1 if _fails != 0 else 0)
