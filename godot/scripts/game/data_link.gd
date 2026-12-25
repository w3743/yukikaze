# data_link.gd — 数据链/中继/JAM 电子战状态机最小忠实移植（上游 updateDataLink 7781-7851 /
# updateRelay 7853-7880 / updateJamEwar 7624-7645；调用点 12443-12444 playing 块）。
# 此前未移植 → mf link.up_state/data_lost/jam_glitch/relay.dist 无活写者（W-hardcode-audit 注记）。
# 写持有者：mf link{dAwacs,dB4,dBanshee,jammed,state,node,relay_t,ok_t,lost_t,sig,penalty}、
# mf up_state/up_t/data_buf、mf jam_interf/jam_glitch/jam_adapt/jam_lvl/jam_interf_cd、
# mf relay{dist,bearing,siege_cd}、combat st link_penalty（spawn_system 1193 消费）。
const LINK_AWACS_R := 900.0
const LINK_B4_R := 600.0
const LINK_BANSHEE_R := 700.0
const LINK_RELAY_R := 2600.0
const RELAY_DELAY := 1.4
const UP_AWACS_RATE := 18.0
const UP_BANSHEE_RATE := 10.0
const UP_RELAY_RATE := 12.0

## 双精度距离/方位（上游 _d3/atan2 为 JS double；Vector3.distance_to 为 float32
## → parity 测试 ulp 级偏差源）。组件 float() 提升为 double 后逐条双精度运算。
static func _dist3(a: Vector3, b: Vector3) -> float:
	var dx := float(a.x) - float(b.x)
	var dy := float(a.y) - float(b.y)
	var dz := float(a.z) - float(b.z)
	return sqrt(dx * dx + dy * dy + dz * dz)

static func _rng(st: Dictionary) -> float:
	var r: Variant = st.get("rng", null)
	if r != null:
		return (r as RandomNumberGenerator).randf()
	return 0.5

static func update_data_link(mf: Dictionary, st: Dictionary, player_pos: Vector3,
		awacs_pos: Variant, b4_pos: Variant, ban_pos: Variant,
		jamming: bool, ew_near: bool, dt: float) -> Array:
	var events: Array = []
	var l: Dictionary = mf.get("link", {})
	var d_awacs := 1e9
	if awacs_pos != null:
		d_awacs = _dist3(player_pos, Vector3(awacs_pos))
	var d_b4 := 1e9
	if b4_pos != null:
		d_b4 = _dist3(player_pos, Vector3(b4_pos))
	var d_ban := 1e9
	if ban_pos != null:
		d_ban = _dist3(player_pos, Vector3(ban_pos))
	l["dAwacs"] = d_awacs
	l["dB4"] = d_b4
	l["dBanshee"] = d_ban
	var env: Dictionary = mf.get("env_i", {})
	l["jammed"] = float(env.get("interf", 0.0)) > 0.35 or jamming   # 上游 7786
	var up_rate_mul := (0.5 if jamming else 1.0) * (0.7 if ew_near else 1.0)
	var direct_awacs := d_awacs <= LINK_AWACS_R and not bool(l["jammed"])
	var direct_ban := d_ban <= LINK_BANSHEE_R and not bool(l["jammed"])
	var relay_ok := d_b4 <= LINK_B4_R and (d_awacs <= LINK_RELAY_R or d_ban <= LINK_RELAY_R)
	var state := "LOST"
	var node := ""
	var up_rate := 0.0
	if direct_awacs:
		state = "DIRECT"
		node = "AWACS"
		up_rate = UP_AWACS_RATE
	elif direct_ban:
		state = "DIRECT"
		node = "BANSHEE"
		up_rate = UP_BANSHEE_RATE
	elif relay_ok:
		state = "RELAY"
		l["relay_t"] = float(l.get("relay_t", 0.0)) + dt
		# 偏差：JS/Godot double 累加末位 ulp 差异 → 延迟边界比较带 1e-9 epsilon
		# （上游 >= 1.4；其余律位精确比对）
		if float(l["relay_t"]) >= RELAY_DELAY - 1e-9:
			node = "B4"
			up_rate = UP_RELAY_RATE
	else:
		l["relay_t"] = maxf(0.0, float(l.get("relay_t", 0.0)) - dt * 2.0)
	if state != "RELAY":
		l["relay_t"] = maxf(0.0, float(l.get("relay_t", 0.0)) - dt * 2.0)
	l["node"] = node
	var buf := float(mf.get("data_buf", 0.0))
	if buf > 0.0 and up_rate > 0.0:
		buf = maxf(0.0, buf - up_rate * up_rate_mul * dt)
		mf["up_state"] = "uploading"
		l["ok_t"] = float(l.get("ok_t", 0.0)) + dt
		l["lost_t"] = 0.0
		if buf <= 0.0:
			var gain := int(round(120.0 + float(mf.get("up_t", 0.0)) * 40.0))
			mf["score"] = int(mf.get("score", 0)) + gain
			mf["up_t"] = 0.0
			mf["up_state"] = "done"
			l["state"] = "COMPLETE"
			events.append({"callsign": "HQ 指挥中心", "text": "数据链上传确认 +" + str(gain),
					"kind": "info"})
		else:
			l["state"] = state
	elif buf > 0.0:
		mf["up_state"] = "hold"
		l["lost_t"] = float(l.get("lost_t", 0.0)) + dt
		l["ok_t"] = 0.0
		l["state"] = "RELAY" if state == "RELAY" else "LOST"
	else:
		l["state"] = "BUFFER"
		l["lost_t"] = maxf(0.0, float(l.get("lost_t", 0.0)) - dt)
	if up_rate > 0.0 and buf > 0.0:
		mf["up_t"] = float(mf.get("up_t", 0.0)) + dt
	mf["data_buf"] = buf
	var best := minf(d_awacs / LINK_AWACS_R, minf(d_b4 / LINK_B4_R, d_ban / LINK_BANSHEE_R))
	var sig_t := clampf(1.0 - best * 0.85, 0.06, 1.0)
	if bool(l["jammed"]):
		sig_t *= 0.45
	l["sig"] = float(l.get("sig", 0.0)) + (sig_t - float(l.get("sig", 0.0))) * minf(1.0, 3.0 * dt)
	l["penalty"] = 1.0 if float(l.get("lost_t", 0.0)) > 10.0 else 0.0
	st["link_penalty"] = float(l.get("penalty", 0.0)) > 0.0   # spawn_system 1193 消费
	# 状态跃迁无线电（cd 6，上游 7843-7850）
	var rl_cd := float(mf.get("link_radio_cd", 0.0)) - dt
	mf["link_radio_cd"] = rl_cd
	var prev_state := str(mf.get("last_link_state", ""))
	var cur_state := str(l.get("state", ""))
	if cur_state != prev_state and rl_cd <= 0.0:
		if cur_state == "RELAY":
			mf["link_radio_cd"] = 6.0
			events.append({"callsign": "B4 疯姑娘", "text": "中继链路建立，数据转发中", "kind": "chat"})
		elif cur_state == "LOST":
			mf["link_radio_cd"] = 6.0
			events.append({"callsign": "AWACS 预警机", "text": "数据链路中断！靠近 B4 或终端恢复", "kind": "warn"})
		elif cur_state == "DIRECT":
			mf["link_radio_cd"] = 6.0
			events.append({"callsign": "AWACS 预警机", "text": "直连数据链恢复", "kind": "info"})
		mf["last_link_state"] = cur_state
	# 上游 7849-7852：hint 检查读跃迁赋值后的 linkRadioCd（非帧首快照）
	if float(l.get("sig", 0.0)) < 0.22 and float(mf.get("link_radio_cd", 0.0)) <= 0.0 \
			and cur_state != "BUFFER":
		mf["link_radio_cd"] = 10.0
		events.append({"callsign": "B4 疯姑娘", "text": "信号衰减，正在调整中继位置", "kind": "dim"})
	return events

# 中继距离/方位（bgBanshee = 中继舰）+ 围攻周期（上游 updateRelay 7853-7880）。
# 返回 {"kind":"siege","n":2} 事件由 glue 消费（spawn_jam ×2 + 警告无线电）。
static func update_relay(mf: Dictionary, st: Dictionary, player_pos: Vector3,
		dt: float, banshee_mode: bool) -> Array:
	var events: Array = []
	var rl: Dictionary = mf.get("relay", {})
	var bg: Variant = mf.get("bg_banshee", null)
	if bg == null:
		rl["dist"] = 0.0
		return events
	var b: Dictionary = bg
	var bp := Vector3(float(b.get("x", 0.0)), float(b.get("y", 0.0)), float(b.get("z", 0.0)))
	rl["dist"] = _dist3(bp, player_pos)
	var f: Vector3 = st.get("f", Vector3(0.0, 0.0, -1.0))
	var yaw := atan2(float(f.x), float(f.z))
	var fc := cos(yaw)
	var fs := sin(yaw)
	var ddx := float(bp.x) - float(player_pos.x)
	var ddz := float(bp.z) - float(player_pos.z)
	rl["bearing"] = atan2(ddx * fc - ddz * fs, ddz * fc + ddx * fs)
	rl["siege_cd"] = float(rl.get("siege_cd", 55.0)) - dt
	if float(rl["siege_cd"]) <= 0.0 and not banshee_mode:
		rl["siege_cd"] = 70.0 + 40.0 * _rng(st)
		events.append({"kind": "siege", "n": 2})
	return events

# JAM 电子战干扰（上游 updateJamEwar 7624-7645）：jam_interf/jam_glitch 周期 +
# 适应等级无线电。jam_adapt 增量写者：main scan-confirm（+6 jam / +2 else）与
# jam 击落边沿（+5，上游 9362）。
static func update_jam_ewar(mf: Dictionary, st: Dictionary, player_pos: Vector3,
		dt: float) -> Array:
	var events: Array = []
	mf["jam_interf"] = maxf(0.0, float(mf.get("jam_interf", 0.0)) - dt)
	mf["jam_glitch"] = maxf(0.0, float(mf.get("jam_glitch", 0.0)) - dt)
	mf["jam_interf_cd"] = float(mf.get("jam_interf_cd", 0.0)) - dt
	var near := 0
	for e_v in st.get("enemies", []):
		var e: Dictionary = e_v
		if not bool(e.get("alive", false)) or str(e.get("ai", "")) != "jam" \
				or float(e.get("dying", 0.0)) > 0.0:
			continue
		var dx := float(e.get("x", 0.0)) - player_pos.x
		var dy := float(e.get("y", 0.0)) - player_pos.y
		var dz := float(e.get("z", 0.0)) - player_pos.z
		if dx * dx + dy * dy + dz * dz < 3200.0 * 3200.0:
			near += 1
	var adapt := float(mf.get("jam_adapt", 0.0))
	if near > 0 and float(mf.get("jam_interf_cd", 0.0)) <= 0.0 \
			and float(mf.get("jam_interf", 0.0)) <= 0.0:
		mf["jam_interf_cd"] = (7.0 + 6.0 * _rng(st)) * (1.0 - adapt / 160.0)
		mf["jam_interf"] = 1.1
		mf["jam_glitch"] = 1.1
		events.append({"callsign": "JAM 干扰", "text": "...SIGNAL LOST...", "kind": "dim"})
	var lvl := int(floor(adapt / 25.0))
	if lvl > int(mf.get("jam_lvl", 0)) and lvl >= 1:
		mf["jam_lvl"] = lvl
		events.append({"callsign": "JAM 干扰",
				"text": "JAM ADAPTING · 适应等级 " + str(lvl) + "，干扰增强", "kind": "info"})
	return events