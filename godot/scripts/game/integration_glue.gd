# integration_glue.gd — P5 最终集成会话胶层：持有每局会话的子系统实例并做每帧 tick。
# 接线对象（均 committed 或已落地）：PodScan（8b46f0a）、Facilities（1ded2c9）、
# EnemyManager（committed + enemy_parity 绿）、FafMode（c31e249）。Banshee（committed，测试绿）→
# 标题按钮 "coming online" 注记（main.gd 侧，记录偏差）。World-wrap → defer（记录）。
# 扫描确认事件 = PodScan.update_scan 返回 {"kind":"intel",...} 且 scan_done 递增。
extends RefCounted

const PodScanCls := preload("res://scripts/recon/pod_scan.gd")
const FacilitiesCls := preload("res://scripts/world/facilities.gd")
const FafModeCls := preload("res://scripts/game/faf_mode.gd")
const BansheeCls := preload("res://scripts/game/banshee.gd")
const BSC_PART_SCALE := 1.5   # banshee PART_SCALE（weapons 镜像 callable 用）
const WorldTextsCls := preload("res://scripts/game/world_texts.gd")
const TerrainCls := preload("res://scripts/flight/terrain.gd")
const WorldWrapCls := preload("res://scripts/world/world_wrap.gd")
const DataLinkCls := preload("res://scripts/game/data_link.gd")
const LockSysCls := preload("res://scripts/combat/lock_system.gd")
const SpawnSystemCls := preload("res://scripts/ai/spawn_system.gd")

var pod = null                    # PodScan 实例
var fac_data: Dictionary = {}
var sam_sites: Array = []
var em: Node = null               # EnemyManager 节点（main 创建并 attach_state）
var combat_st: Dictionary = {}
var faf_state: Dictionary = {}
var faf_active := false
var demo_enemy: Dictionary = {}   # DEMO=4 脚本靶（静态敌字典）
var ww = null                     # WorldWrap 实例（W1）
var ciws_ents: Array = []         # W-sub：机场 CIWS 炮塔实体（init_ciws 此前零调用者）
var wrap_visuals: Array = []      # 视觉节点（设施 mi / 云海 sprite）——world_shifted 随移

func start_recon(st: Dictionary) -> void:
	combat_st = st
	banshee = BansheeCls.new()
	banshee.seed_rng(101)
	pod = PodScanCls.new()
	pod.seed_rng(20261225)
	pod.reset_for_game()
	var tf := func(x: float, z: float) -> float:
		return TerrainCls.terrain_height_at(x, z)
	fac_data = FacilitiesCls.init_facilities(tf, TerrainCls.AF_X, TerrainCls.AF_Z, 48000.0)
	sam_sites = FacilitiesCls.init_sam_sites(TerrainCls.AF_X, TerrainCls.AF_Z, tf)
	# W-sub：CIWS 实体初始化——此前 init_ciws 零调用者 → ciws_ents 恒空 → 炮塔全死
	ciws_ents = FacilitiesCls.init_ciws(tf, TerrainCls.AF_X, TerrainCls.AF_Z)
	st["facilities"] = fac_data["facilities"]
	st["sam_sites"] = sam_sites
	st["ciws_ents"] = ciws_ents
	# W1：WorldWrap 状态键补齐（combat st 缺者）+ 机场重定位追踪器
	ww = WorldWrapCls.new()
	ww.reset_for_game(st)
	for k in ["kill_marks", "parts", "anomalies", "fac_bullets", "ciws_ents",
			"ciws_bullets", "clouds", "sea_clouds", "ban_pool", "texts"]:
		if not st.has(k):
			st[k] = []
	if not st.has("camera"):
		st["camera"] = {}
	if not st.has("airport"):
		st["airport"] = {"x": TerrainCls.AF_X, "z": TerrainCls.AF_Z,
			"y": TerrainCls.terrain_height_at(TerrainCls.AF_X, TerrainCls.AF_Z)}
	if not st.has("terrain_height_fn"):
		st["terrain_height_fn"] = tf
	# 设施视觉节点由 main.gd 依 fac_data 生成（简单 primitive per type）

func start_faf(st: Dictionary, mf_state: Dictionary) -> Array:
	# W5：FAF 入口——faf_enter 契约要求 player 为 FafFlight 形状（pos/quat/speed/…）；
	# 此前 main 从不调用 start_faf（账本 §3 入口缺失根因）。
	faf_active = true
	mf = mf_state
	faf_state = {
		"player": {
			"pos": Vector3(TerrainCls.AF_X, 725.0 + 3.2, TerrainCls.AF_Z + 650.0),
			"quat": Quaternion.IDENTITY, "speed": 0.0,
			"vx": 0.0, "vy": 0.0, "vz": 0.0,
			"grounded": true, "eng_on": false,
			"hp": 100.0, "hpMax": 100.0, "shield": 50.0, "shieldMax": 50.0,
			"_thr": 0.0, "_mPitch": 0.0, "_rol": 0.0,
		},
		"mstick": {"rx": 0.0, "ry": 0.0, "hold": 0.0},
		"af_y": 725.0,
		"af_x": TerrainCls.AF_X, "af_z": TerrainCls.AF_Z,
	}
	var fev: Dictionary = FafModeCls.faf_enter(faf_state)
	# faf_enter 的全部状态键（player/mstick/faf/fireHeld/flareHeld/fafLook/…）
	# 迁移到 mf_state——update_faf_flight/update_faf_world 读同一对象。
	for k in faf_state.keys():
		if k != "player" and k != "mstick":
			mf_state[k] = faf_state[k]
	mf_state["player"] = faf_state["player"]
	mf_state["mstick"] = faf_state["mstick"]
	mf_state["ciws_ents"] = ciws_ents   # W-sub：faf update_faf_world 的 CIWS 驱动读 mf
	var tfh := func(x: float, z: float) -> float: \
		return TerrainCls.terrain_height_at(x, z)
	faf_state["terrain_h"] = tfh   # GAP2：update_faf_flight 读 state.terrain_h
	mf_state["terrain_h"] = tfh
	mf_state["mode"] = "faf"
	var out: Array = []
	for t_v in fev.get("text", []):
		out.append({"kind": "text", "text": str(t_v)})
	for r_v in fev.get("radio", []):
		var rd: Dictionary = r_v
		out.append({"kind": "radio", "text": str(rd.get("text", ""))})
	return out

func register_visual(node: Node3D) -> void:
	wrap_visuals.append(node)

var mf: Dictionary = {}          # W5/W7：main 注入的 MissionFlow 状态

## W7：女妖接线——spawn（标题 banshee 按钮 → mf banshee=true）/ 巡航 tick /
## 部位命中（玩家子弹 6 / 导弹 40 vs 部位球）/ 防御 vs 玩家。
## banshee_model 未落地 → main 侧占位盒；本方法只产逻辑事件。
var banshee = null

func tick_banshee(st: Dictionary, dt: float) -> Array:
	var evs: Array = []
	if mf.get("banshee", false) or str(mf.get("mode", "")) == "banshee":
		if not mf.get("banshee_spawned", false):
			var sev: Array = banshee.spawn_banshee(st, 1)
			mf["banshee_spawned"] = true
			for sv in sev:
				var se: Dictionary = sv
				if str(se.get("kind", "")) == "announce":
					evs.append({"kind": "comm", "text": str(se.get("text", ""))})
	if banshee.current.is_empty():
		st.erase("banshee")
		st.erase("banshee_hit")
		return evs
	var ban: Dictionary = banshee.current
	# 活形状镜像：weapons.update_bullets 的女妖分支读 st["banshee"] +
	# st["banshee_hit"] Callable(bnd,x,y,z)->float（伤害倍率）；未镜像前该分支
	# 在活路径恒死（st 无写者）。callable 内同步扣部位 hp（weapons 扣 current hp）。
	st["banshee"] = ban
	st["banshee_hit"] = func(bnd: Dictionary, x: float, y: float, z: float) -> float:
		var cat: int = banshee.part_category_at(Vector3(x, y, z))
		if cat <= 0:
			return 0.0
		var pt: Vector3 = Vector3(x, y, z)
		for p_v in (bnd.get("parts", []) as Array):
			var p: Dictionary = p_v
			if bool(p.get("destroyed", false)):
				continue
			var pc := Vector3(float(bnd.get("x", 0.0)) + float(p.get("ox", 0.0)) * BSC_PART_SCALE,
				float(bnd.get("y", 0.0)) + float(p.get("oy", 0.0)) * BSC_PART_SCALE,
				float(bnd.get("z", 0.0)) + float(p.get("oz", 0.0)) * BSC_PART_SCALE)
			var rr := float(p.get("r", 0.0)) * BSC_PART_SCALE + 12.0
			if pt.distance_squared_to(pc) < rr * rr:
				p["hp"] = float(p.get("hp", 0.0)) - 6.0 * float(cat)
				if float(p["hp"]) <= 0.0:
					p["destroyed"] = true
				break
		return 6.0 * float(cat)
	var bpos := Vector3(float(ban.get("x", 0.0)), float(ban.get("y", 0.0)),
		float(ban.get("z", 0.0)))
	var br := BansheeCls.HULL_SPHERE     # 上游 hull 球门限；部位球在系统内再判
	for b_v in st.get("p_bullets", []):   # GAP1：活 combat 键为 p_bullets
		var b: Dictionary = b_v
		if not bool(b.get("alive", true)):
			continue
		var bp: Vector3 = b.get("pos", Vector3(float(b.get("x", 0.0)),
			float(b.get("y", 0.0)), float(b.get("z", 0.0))))
		if bp.distance_to(bpos) < br:
			var cat: int = banshee.apply_part_damage(bp, 6.0)
			if cat > 0:
				evs.append({"kind": "part_hit", "cat": cat})
	for m_v in st.get("missiles", []):
		var m: Dictionary = m_v
		if not bool(m.get("alive", true)):
			continue
		var mp: Vector3 = m.get("pos", Vector3(float(m.get("x", 0.0)),
			float(m.get("y", 0.0)), float(m.get("z", 0.0))))
		if mp.distance_to(bpos) < br:
			var cat2: int = banshee.apply_part_damage(mp, 40.0)
			if cat2 > 0:
				evs.append({"kind": "part_hit", "cat": cat2})
	var bevs: Array = banshee.update_banshee(st, dt)
	var dev: Array = banshee.update_banshee_defense(st, dt)
	for e_v in bevs:
		var e: Dictionary = e_v
		match str(e.get("kind", "")):
			"boom":
				evs.append({"kind": "boom", "pos": e.get("pos", null)})
			"finish":
				evs.append({"kind": "finish", "score": float(e.get("score", 9000.0))})
			_:
				evs.append(e)
	for e_v in dev:
		evs.append(e_v)
	return evs

## W3：kill mark 生产——敌 dying 边沿 → KILL；设施 alive true→false 边沿 → HIT。
func _produce_kill_marks(st: Dictionary) -> void:
	var marks: Array = st["kill_marks"]
	var i := 0
	for e_v in st.get("enemies", []):
		var e: Dictionary = e_v
		var ed := float(e.get("dying", 0.0))
		var pd := float(e.get("_pdy", 0.0))     # 内部字段（Dictionary 键按内容哈希，不可作引用键）
		e["_pdy"] = ed
		if ed > 0.0 and pd <= 0.0:
			marks.append({"id": int(e.get("id", i)), "x": float(e.get("x", 0.0)),
				"y": float(e.get("y", 0.0)), "z": float(e.get("z", 0.0)),
				"t": 0.0, "label": "KILL", "life": 2.0,
				"ai": str(e.get("ai", ""))})   # W-link-state：jam 击落适应值判别
			# G1/W12：上游 addText3D 击坠位——世界锚定得分浮字
			WorldTextsCls.produce_world_text(st, float(e.get("x", 0.0)),
				float(e.get("y", 0.0)), float(e.get("z", 0.0)),
				"+" + str(int(e.get("score", 100))))
		i += 1
	var j := 0
	for f_v in st.get("facilities", []):
		var f: Dictionary = f_v
		var al := bool(f.get("alive", true))
		var pa: Variant = f.get("_palive", null)   # 内部字段同上
		f["_palive"] = al
		if pa != null and bool(pa) and not al:
			marks.append({"id": int(f.get("id", 1000 + j)), "x": float(f.get("x", 0.0)),
				"y": float(f.get("y", 0.0)), "z": float(f.get("z", 0.0)),
				"t": 0.0, "label": "HIT", "life": 2.0})
			# G1/W12：设施毁伤世界浮字
			WorldTextsCls.produce_world_text(st, float(f.get("x", 0.0)),
				float(f.get("y", 0.0)), float(f.get("z", 0.0)), "HIT")
		j += 1

func faf_respawn() -> Array:
	if ww == null:
		return []
	return ww.faf_respawn(combat_st)

func _player_dict(flight_st: Dictionary) -> Dictionary:
	var q: Quaternion = flight_st["quat"]
	var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)
	var p: Vector3 = flight_st["pos"]
	return {"alive": true, "fwd": f, "x": p.x, "y": p.y, "z": p.z}

## 每帧子系统 tick。返回 {"confirm": bool, "intel": Dictionary|null}。
func tick(dt: float, held: Dictionary, just: Dictionary, flight_st: Dictionary) -> Dictionary:
	var out := {"confirm": false, "intel": null}
	if pod == null:
		return out
	# 吊舱控制（InputBus held/just）
	if just.get("pod_toggle", false):
		pod.toggle_pod()
	if just.get("pod_zoom_in", false):
		pod.zoom_key(true)
	if just.get("pod_zoom_out", false):
		pod.zoom_key(false)
	if pod.on and pod.cam:
		var yi := (1.0 if held.get("yaw_left", false) else 0.0) - (1.0 if held.get("yaw_right", false) else 0.0)
		var pi := (1.0 if held.get("move_pitch_up", false) else 0.0) - (1.0 if held.get("move_pitch_down", false) else 0.0)
		pod.pan_tilt(yi, pi, dt)
	# 扫描锥 against 活敌机（含 DEMO 脚本靶）
	var targets: Array = combat_st.get("enemies", [])
	if not demo_enemy.is_empty():
		targets = targets.duplicate()
		targets.append(demo_enemy)
	var pl := _player_dict(flight_st)
	var evs: Array = pod.update_scan(dt, pl, targets)
	for e_v in evs:
		var e: Dictionary = e_v
		if str(e.get("kind", "")) == "intel":
			out["confirm"] = true
			out["intel"] = e
	# 设施：SAM 站点 + 设施逻辑 tick
	var enemies_live: Array = combat_st.get("enemies", [])
	# W-effect-audit：SAM salvo 事件此前被丢弃 →  salvo 导弹不入 st.missiles → 阵地防御惰性
	var sam_ev: Dictionary = FacilitiesCls.update_sam_sites(dt, sam_sites, enemies_live)
	for sal_v in sam_ev.get("salvos", []):
		var sal: Dictionary = sal_v
		# 池余量门（128 上限的 75%）：salvo  inflow 不挤占玩家/敌导弹回收窗口
		# （load_stress 尾相回收断言的前提 = 注入停止后净减少）
		if (combat_st["missiles"] as Array).size() >= 96:
			break
		for sm_v in sal.get("missiles", []):
			combat_st["missiles"].append(sm_v)
	FacilitiesCls.update_facilities(dt, combat_st)
	# W-sub：CIWS 炮塔 + 设施弹活驱动（recon 相位；faf 相位由 update_faf_world 驱动，
	# 双驱动会对同一实体逐帧双倍积分 → faf_active 门控）
	if not faf_active:
		var ciws_comm := false
		for c_v in ciws_ents:
			var cev: Dictionary = FacilitiesCls.update_ciws(c_v, dt, combat_st)
			if bool(cev.get("radio", false)):
				ciws_comm = true
		FacilitiesCls.update_fac_bullets(dt, combat_st)
		if ciws_comm:
			var lcomm0: Array = out.get("comm", [])
			lcomm0.append({"callsign": "BANSHEE", "text": "BANSHEE CIWS ACTIVE / 近防系统接战",
					"kind": "info"})   # 上游 10079 radio.push
			out["comm"] = lcomm0
	# W-sub：CIWS 曳光弹移动+命中（两相位均驱动——弹列表独立于 fac_bullets/ciws 驱动门）
	FacilitiesCls.update_ciws_bullets(dt, combat_st)
	# W-link-state：数据链/中继/JAM ewar 活驱动（上游 12443-12444 playing 块）
	if mf != null:
		# W-link-state：上游 dataBuf 单全局 → pod 持有者镜像入 mf（link 消费后回写 pod）
		if pod != null:
			mf["data_buf"] = float(pod.data_buf)
			mf["data_lost"] = int(pod.data_lost)
		var cpl: Dictionary = combat_st.get("player", {})
		var ppos := Vector3(float(cpl.get("x", 0.0)), float(cpl.get("y", 0.0)),
				float(cpl.get("z", 0.0)))
		var lnodes: Dictionary = mf.get("link_nodes", {})
		var bgv: Variant = mf.get("bg_banshee", null)
		var ban_pos: Variant = null
		if bgv != null:
			var bgd: Dictionary = bgv
			ban_pos = Vector3(float(bgd.get("x", 0.0)), float(bgd.get("y", 0.0)),
					float(bgd.get("z", 0.0)))
		var ewn: bool = LockSysCls.ew_near_player(combat_st)
		var dlev: Array = DataLinkCls.update_data_link(mf, combat_st, ppos,
				lnodes.get("awacs", null), lnodes.get("b4", null), ban_pos,
				bool(cpl.get("jamming", false)), ewn, dt)
		var rlev: Array = DataLinkCls.update_relay(mf, combat_st, ppos, dt,
				bool(combat_st.get("banshee_mode", false)))
		var ewev: Array = DataLinkCls.update_jam_ewar(mf, combat_st, ppos, dt)
		var lcomm: Array = out.get("comm", [])
		for ev_l in dlev:
			var el: Dictionary = ev_l
			lcomm.append({"callsign": str(el.get("callsign", "WSO")),
					"text": str(el.get("text", "")), "kind": str(el.get("kind", "info"))})
		for ev_r in rlev:
			var er: Dictionary = ev_r
			if str(er.get("kind", "")) == "siege":
				for k in range(int(er.get("n", 2))):
					var ang := 0.9 + 2.1 * float(k)
					SpawnSystemCls.spawn_jam(combat_st, "diamond",
							ppos.x + cos(ang) * 1800.0, 700.0, ppos.z + sin(ang) * 1800.0)
				lcomm.append({"callsign": "AWACS 预警机",
						"text": "JAM 编队正在围攻中继舰，下方交火！", "kind": "warn"})
		for ev_e in ewev:
			var ee: Dictionary = ev_e
			lcomm.append({"callsign": str(ee.get("callsign", "WSO")),
					"text": str(ee.get("text", "")), "kind": str(ee.get("kind", "info"))})
		out["comm"] = lcomm
		if pod != null:
			pod.data_buf = float(mf.get("data_buf", 0.0))
	# W3：kill mark 生产 + 寿命推进 + 过期清理（上游 8980 t>2）
	_produce_kill_marks(combat_st)
	var marks: Array = combat_st["kill_marks"]
	for m_v in marks:
		var mk: Dictionary = m_v
		mk["t"] = float(mk.get("t", 0.0)) + dt
	if ww != null:
		ww.prune_expired(combat_st)
		# W1：世界回绕判定 + 27 类平移 + 视觉节点随移
		var wevs: Array = ww.wrap_world(combat_st)
		for w_v in wevs:
			var we: Dictionary = w_v
			if str(we.get("kind", "")) != "world_shifted":
				continue
			var wdx := float(we.get("dx", 0.0))
			var wdz := float(we.get("dz", 0.0))
			# G1/W12：texts 已由 shift_world 随移（仅世界文本）；此处补飞行状态——
			# 否则下一帧 flight→combat 镜像把未平移的 pos 写回玩家，回绕被抹掉。
			var fp: Vector3 = flight_st["pos"]
			flight_st["pos"] = Vector3(fp.x + wdx, fp.y, fp.z + wdz)
			# W-dual：FAF 相位 _fc_st 每帧自 mf player.pos 重建（main 1512）——
			# 只平移 flight_st 的写次帧即被覆盖丢弃；权威持有者为 mf player.pos。
			if mf != null and mf.has("player"):
				var mp: Vector3 = mf["player"].get("pos", fp)
				mf["player"]["pos"] = Vector3(mp.x + wdx, mp.y, mp.z + wdz)
			for n_v in wrap_visuals:
				var nd: Node3D = n_v
				nd.global_position = Vector3(nd.global_position.x + wdx,
					nd.global_position.y, nd.global_position.z + wdz)
	# 敌我管理器（AI/生成/视觉）
	if em != null:
		var pp: Vector3 = flight_st["pos"]
		em.set_player(pp.x, pp.y, pp.z, flight_st["quat"], true)
		em.tick(dt)
	# FAF 相位
	# 审计：update_faf_world 仅由 main（mf_state）单驱动并消费事件——此处第二次
	# 调用曾对共享的 player/faf 内层键每帧双积分（faF 飞行/计时 2× 速率）。
	return out

## DEMO=4 脚本靶：玩家前方 1500 m 静态敌机（type delta → 可扫）。
func spawn_demo_enemy(flight_st: Dictionary) -> Dictionary:
	var q: Quaternion = flight_st["quat"]
	var f: Vector3 = q * Vector3(0.0, 0.0, -1.0)
	var p: Vector3 = flight_st["pos"]
	# 地面靶（吊舱俯仰钳制 -31°..-86° → 水平目标在锥外；上游吊舱扫下方）
	var ex := p.x + f.x * 900.0
	var ez := p.z + f.z * 900.0
	var ey := TerrainCls.terrain_height_at(ex, ez) + 60.0
	demo_enemy = {
		"id": 9001, "type": "delta", "alive": true, "dying": 0.0, "mimic": false,
		"mimic_done": false, "x": ex, "y": ey, "z": ez,
		"hp": 4, "hpMax": 4, "ai": "jam", "peaceful": true, "tutorial": true,
	}
	return demo_enemy

func pod_state() -> Dictionary:
	if pod == null:
		return {}
	return {"on": pod.on, "cam": pod.cam, "fov": pod.fov, "scan_done": pod.scan_done,
		"scan_t": pod.scan_t, "data_buf": pod.data_buf, "score": pod.score}