'use strict';
/* Strict parity-reference generator #5 for the GDScript 1:1 port (data link / relay /
 * jam-ewar state machine). Extracts real source text (brace matched, never retyped) from
 * C:/pinoeer/自制游戏/index.html (read-only Three.js original), evaluates in a vm sandbox
 * with stubs, and emits data_link_ref.json into this directory.
 * Zero deps. Deterministic (seeded LCG + fixed dt).
 *
 * CLOSURE (traced by reading the call graph):
 *   updateJamEwar (7624) + updateDataLink (7781) + updateRelay (7853);
 *   helpers _d3 + clamp + ewNearPlayer (6782) extracted live;
 *   var lines: linkRadioCd/lastLinkState/upState/upT/upRateMul/upGain/dataBuf/dataLost?
 *   (dataBuf global) + jamAdapt/jamLvl/jamInterf/jamInterfCd/jamGlitch + LINK_*_R consts;
 *   objects: link/relay/player/enemies/bgBanshee/bansheeRef/awacsEnt/b4Ent synthetic.
 * STUBS: Math.random → seeded LCG (single stream, seed in json); radio/yukiSay/sfx →
 *   recorders; spawnJAM → count recorder (siege); playerForward → fixed (0,0,-1).
 * SCENARIOS (synthetic, per audit directive):
 *   s1 idle        : no nodes, no jam, empty buffer → BUFFER baseline;
 *   s2 direct      : awacs ≤900, buffer 50 → DIRECT/AWACS upload consumption + upGain;
 *   s3 jammed      : interf 0.6 + awacs near → jammed blocks direct → RELAY/LOST + sig;
 *   s4 relay       : b4 ≤600 + bgBanshee ≤2600 → RELAY → relay_t 1.4 → node B4 → upload;
 *   s5 siege       : relay.siegeCd 0.1 → siege spawn ×2 + warn radio;
 *   s6 jamewar     : jam enemy <3200 → jamInterf/jamGlitch 1.1; jamAdapt 30 → level radio.
 * DEVIATIONS (mirrored in json "deviations"):
 *   - RNG stream: upstream rand() shared Math.random stream vs port _rng(st) Godot
 *     RandomNumberGenerator — post-reset cd VALUES differ; first-cycle event timing
 *     (deterministic decrements) compares exactly; traces exclude post-reset cd values.
 *   - port update_data_link returns radio events instead of pushing to radio global —
 *     trace compares recorder-equivalent event lists.
 *   - port data_buf holder mirrors pod; trace compares the consumed holder value.
 */
const fs = require('fs');
const crypto = require('crypto');
const vm = require('vm');

const SRC_PATH = 'C:/pinoeer/自制游戏/index.html';
const OUT_DIR = __dirname;
const src = fs.readFileSync(SRC_PATH, 'utf8');
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

function findBalanced(s, from) {
  let i = from, depth = 0, str = null, com = null;
  while (i < s.length) {
    const ch = s[i], nx = s[i + 1];
    if (com) {
      if (com === 'l') { if (ch === '\n') com = null; }
      else if (ch === '*' && nx === '/') { com = null; i += 2; continue; }
      i++; continue;
    }
    if (str) {
      if (ch === '\\') { i += 2; continue; }
      if (ch === str) str = null;
      i++; continue;
    }
    if (ch === '/' && nx === '/') { com = 'l'; i += 2; continue; }
    if (ch === '/' && nx === '*') { com = 'b'; i += 2; continue; }
    if (ch === '"' || ch === "'" || ch === '`') { str = ch; i++; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') { depth--; if (depth === 0) return i; }
    i++;
  }
  return -1;
}
function extractFn(name) {
  const re = new RegExp('function\\s+' + name + '\\s*\\(');
  const m = re.exec(src);
  if (!m) throw new Error('fn not found: ' + name);
  const ob = src.indexOf('{', m.index);
  const cb = findBalanced(src, ob);
  return src.slice(m.index, cb + 1);
}

const fns = ['updateJamEwar', 'updateDataLink', 'updateRelay', 'ewNearPlayer', '_d3', 'clamp', 'rand']
  .map(extractFn).join('\n');

/* var/const lines the traced functions read/write */
const consts = [
  'var LINK_AWACS_R = 900, LINK_B4_R = 600, LINK_BANSHEE_R = 700, LINK_RELAY_R = 2600;',
  'var jamAdapt = 0, jamLvl = 0, jamInterf = 0, jamInterfCd = 16, jamGlitch = 0;',
  'var linkRadioCd = 0, lastLinkState = "BUFFER";',
  'var score = 0; var bansheeMode = false; var JAM_MAX = 6; var TAU = Math.PI * 2;',
  'var upState = "idle", upT = 0, upRateMul = 1, upGain = 0, dataBuf = 0;',
  'var link = {state:"BUFFER",sig:0,relayT:0,okT:0,lostT:0,node:"",jammed:false,penalty:0,dAwacs:1e9,dB4:1e9,dBanshee:1e9};',
  'var relay = {dist:0,bearing:0,siegeCd:55};',
].join('\n');

const LCG_SEED = 987654321;
const DT = 1 / 60;

function makeSandbox(sc) {
  let lcgState = LCG_SEED >>> 0;
  const lcg = () => {
    lcgState = (lcgState * 1664525 + 1013904223) >>> 0;
    return lcgState / 4294967296;
  };
  const radioRec = [];
  const sandbox = {
    Math: Object.create(Math),
    console,
    clamp: undefined,
    radio: { push: (cs, tx, kd) => radioRec.push([cs, tx, kd]) },
    yukiSay: (tx, kd) => radioRec.push(['YUKI', tx, kd]),
    sfx: (k) => radioRec.push(['SFX', k, '']),
    spawnJAM: (ty, x, y, z) => { radioRec.push(['SIEGE', ty, 0]); },
    playerForward: () => ({ x: 0, y: 0, z: -1 }),
    __rec: radioRec,
    __lcg: lcg,
  };
  sandbox.Math.random = lcg;
  sandbox.clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  // scenario globals
  sandbox.player = { x: sc.px, y: sc.py, z: sc.pz, jamming: !!sc.jamming, alive: true };
  sandbox.enemies = sc.enemies || [];
  sandbox.awacsEnt = sc.awacs ? { x: sc.awacs[0], y: sc.awacs[1], z: sc.awacs[2] } : null;
  sandbox.b4Ent = sc.b4 ? { x: sc.b4[0], y: sc.b4[1], z: sc.b4[2] } : null;
  sandbox.bansheeRef = sc.banRef || null;
  sandbox.bgBanshee = sc.bg ? { x: sc.bg[0], y: sc.bg[1], z: sc.bg[2], alive: true } : null;
  sandbox.envI = { interf: sc.interf || 0, roadDist: 99999, emp: 0, empCd: 50 };
  sandbox.dataBuf = sc.buf || 0;
  sandbox.jamAdapt = sc.adapt || 0;
  sandbox.relay = { dist: 0, bearing: 0, siegeCd: sc.siegeCd != null ? sc.siegeCd : 55 };
  sandbox.link = { state: 'BUFFER', sig: 0, relayT: 0, okT: 0, lostT: 0, node: '',
    jammed: false, penalty: 0, dAwacs: 1e9, dB4: 1e9, dBanshee: 1e9 };
  sandbox.upState = 'idle'; sandbox.upT = 0; sandbox.upRateMul = 1; sandbox.upGain = 0;
  sandbox.jamInterf = 0; sandbox.jamGlitch = 0; sandbox.jamLvl = 0;
  sandbox.jamInterfCd = sc.jamCd != null ? sc.jamCd : 0;
  sandbox.linkRadioCd = 0; sandbox.lastLinkState = 'BUFFER';
  return sandbox;
}

function snap(sb) {
  const l = sb.link, r = sb.relay;
  return {
    st: l.state, node: l.node, sig: l.sig, relayT: l.relayT, okT: l.okT, lostT: l.lostT,
    jammed: l.jammed, pen: l.penalty, dAw: l.dAwacs, dB4: l.dB4, dBan: l.dBanshee,
    up: sb.upState, buf: sb.dataBuf, upT: sb.upT, score: sb.score | 0,
    rDist: r.dist, rBear: r.bearing, rSiege: r.siegeCd,
    jI: sb.jamInterf, jG: sb.jamGlitch, jA: sb.jamAdapt, jL: sb.jamLvl,
    sieges: sb.__rec.filter(e => e[0] === 'SIEGE').length,
    radios: sb.__rec.filter(e => e[0] !== 'SIEGE').length,
  };
}

const SCENARIOS = [
  { name: 's1_idle', px: 0, py: 10500, pz: 0, steps: 60,
    interf: 0, jamming: false, buf: 0 },
  { name: 's2_direct', px: 1000, py: 10500, pz: 0, steps: 400,
    awacs: [1500, 10500, 300], buf: 50, interf: 0 },
  { name: 's3_jammed', px: 1000, py: 10500, pz: 0, steps: 200,
    awacs: [1500, 10500, 300], buf: 50, interf: 0.6 },
  { name: 's4_relay', px: 5000, py: 900, pz: 5000, steps: 400,
    b4: [5400, 900, 5300], bg: [5000, 900, 7000], buf: 50, interf: 0 },
  { name: 's5_siege', px: 5000, py: 900, pz: 5000, steps: 120,
    b4: [5400, 900, 5300], bg: [5000, 900, 7000], buf: 0, interf: 0, siegeCd: 0.1 },
  { name: 's6_jamewar', px: 0, py: 900, pz: 0, steps: 200,
    enemies: [{ alive: true, ai: 'jam', dying: 0, x: 1500, y: 900, z: 0 }],
    adapt: 30, jamCd: 0, buf: 0, interf: 0 },
];

const out = { format: 'data_link_ref_v1', dt: DT, lcgSeed: LCG_SEED, scenarios: [] };
for (const sc of SCENARIOS) {
  const sb = makeSandbox(sc);
  const ctx = vm.createContext(sb);
  vm.runInContext(consts + '\n' + fns, ctx);
  // scenario globals applied AFTER const declarations (vars clobber sandbox pre-sets)
  const setup = [
    'player = { x: %f, y: %f, z: %f, jamming: %s, alive: true };',
    'enemies = %s;',
    'awacsEnt = %s;',
    'b4Ent = %s;',
    'bgBanshee = %s;',
    'bansheeRef = null;',
    'envI = { interf: %f, roadDist: 99999, emp: 0, empCd: 50 };',
    'dataBuf = %f;',
    'jamAdapt = %f;',
    'jamInterf = 0; jamGlitch = 0; jamLvl = 0; jamInterfCd = %f;',
    'relay = { dist: 0, bearing: 0, siegeCd: %f };',
    'link = { state: "BUFFER", sig: 0, relayT: 0, okT: 0, lostT: 0, node: "", jammed: false, penalty: 0, dAwacs: 1e9, dB4: 1e9, dBanshee: 1e9 };',
    'upState = "idle"; upT = 0; upRateMul = 1; upGain = 0; score = 0;',
    'linkRadioCd = 0; lastLinkState = "BUFFER"; bansheeMode = false;',
  ].join('\n');
  const vec3 = (v) => v ? `{ x: ${v[0]}, y: ${v[1]}, z: ${v[2]} }` : 'null';
  vm.runInContext(
    setup
      .replace('%f', sc.px).replace('%f', sc.py).replace('%f', sc.pz)
      .replace('%s', sc.jamming ? 'true' : 'false')
      .replace('enemies = %s;', 'enemies = ' + JSON.stringify(sc.enemies || []))
      .replace('awacsEnt = %s;', 'awacsEnt = ' + vec3(sc.awacs))
      .replace('b4Ent = %s;', 'b4Ent = ' + vec3(sc.b4))
      .replace('bgBanshee = %s;', 'bgBanshee = ' + vec3(sc.bg))
      .replace(/interf: %f/, 'interf: ' + (sc.interf || 0))
      .replace('dataBuf = %f;', 'dataBuf = ' + (sc.buf || 0))
      .replace('jamAdapt = %f;', 'jamAdapt = ' + (sc.adapt || 0))
      .replace('jamInterfCd = %f;', 'jamInterfCd = ' + (sc.jamCd != null ? sc.jamCd : 16))
      .replace('siegeCd: %f', 'siegeCd: ' + (sc.siegeCd != null ? sc.siegeCd : 55)),
    ctx);
  vm.runInContext('function __step(dt){ updateJamEwar(dt); updateDataLink(dt); updateRelay(dt); }', ctx);
  const trace = [];
  for (let i = 0; i < sc.steps; i++) {
    vm.runInContext('__step(' + DT + ')', ctx);
    trace.push(Object.assign({ step: i, t: +(i * DT).toFixed(6) }, snap(sb)));
  }
  out.scenarios.push({ scenario: sc.name, dt: DT, steps: sc.steps, trace });
}
out.deviations = [
  'rng: upstream rand() LCG stream vs port _rng(st) Godot RandomNumberGenerator — post-reset cd values differ; first-cycle event timing compares exactly; traces exclude post-reset cd values.',
  'radio: port returns event arrays instead of pushing to radio global — recorder-equivalent counts compared.',
  'data_buf: port mirrors pod holder; consumed holder value compared.',
  'score: upstream score global outside traced closure — upGain accumulation compared via upT/buf laws.',
];
fs.writeFileSync(OUT_DIR + '/data_link_ref.json', JSON.stringify(out));
fs.writeFileSync(OUT_DIR + '/meta5.json', JSON.stringify({
  srcSha: sha(src), fns: ['updateJamEwar', 'updateDataLink', 'updateRelay', 'ewNearPlayer', '_d3', 'clamp'],
  generated: new Date().toISOString(),
}));
console.log('GEN5_OK scenarios=' + out.scenarios.length +
  ' trace0=' + JSON.stringify(out.scenarios[0].trace[0]).slice(0, 160));