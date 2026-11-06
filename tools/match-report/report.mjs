#!/usr/bin/env node
// Match report: renders a Futbol Activity Tracker FIT file as ONE self-contained
// HTML page (inline CSS and SVG only: no scripts, fonts, CDNs or map tiles, so it
// works offline and nothing about the match leaves the file).
//
//   node tools/match-report/report.mjs <file.fit> [-o out.html] [--units metric|statute]
//   node tools/match-report/report.mjs --self-test [-o sample.html]
//
// Exit codes: 0 report written (or self-test passed), 1 self-test failed,
// 2 usage, read or decode error.
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, extname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { Decoder, Encoder, Profile, Stream } from "@garmin/fitsdk";

const HERE = dirname(fileURLToPath(import.meta.url));
const FIT_CHECK = join(HERE, "..", "fit-check", "check.mjs");
const USAGE = `Usage:
  node tools/match-report/report.mjs <file.fit> [-o out.html] [--units metric|statute]
  node tools/match-report/report.mjs --self-test [-o sample.html]
  -o FILE          Output HTML (default: <file>.html next to the FIT file).
  --units U        metric (km, km/h; default) or statute (mi, mph).
  --self-test      Render synthetic matches and check the HTML. With -o, also
                   save the synthetic two-half report there.`;
const POSITIONS = ["None", "GK", "DEF", "MID", "FWD"];   // docs/fit-schema.md
const C = { bg: "#000", card: "#111", line: "#2a2a2a", text: "#fff", dim: "#9a9a9a",
  green: "#00AA55", home: "#0055AA", away: "#AA0000", amber: "#FFAA00" };
const ZONE_COLORS = ["#6b6b6b", "#0055AA", "#00AA55", "#FFAA00", "#AA0000"];
const SEMI_TO_DEG = 180 / 2 ** 31;
const FIT_EPOCH_S = 631065600;   // 1989-12-31T00:00:00Z in Unix seconds

class UsageError extends Error {}
function parseArgs(argv) {
  const opts = { file: null, out: null, units: "metric", selfTest: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--self-test") opts.selfTest = true;
    else if (a === "-h" || a === "--help") throw new UsageError("");
    else if (a === "-o" || a === "--out") {
      if (i + 1 >= argv.length) throw new UsageError(`${a} needs a file name`);
      opts.out = argv[++i];
    } else if (a === "--units") {
      const v = argv[++i];
      if (v !== "metric" && v !== "statute") throw new UsageError("--units needs metric or statute");
      opts.units = v;
    } else if (a.startsWith("-")) throw new UsageError(`unknown option ${a}`);
    else if (opts.file == null) opts.file = a;
    else throw new UsageError(`unexpected argument ${a}`);
  }
  if (!opts.selfTest && opts.file == null) throw new UsageError("missing FIT file");
  return opts;
}

// --- decoding (same approach as tools/fit-check/check.mjs) -------------------
function decode(bytes) {
  const stream = Stream.fromBuffer(Buffer.from(bytes));
  if (!Decoder.isFIT(stream)) return { messages: {}, errors: ["not a FIT file"], integrity: false };
  const decoder = new Decoder(stream);
  const integrity = decoder.checkIntegrity();
  const { messages, errors } = decoder.read();
  return { messages, errors, integrity };
}
const asString = (v) => (Array.isArray(v) ? v.join("") : v);
const ms = (t) => (t instanceof Date ? t.getTime() : t == null ? NaN : Number(t));
const num = (v) => (typeof v === "number" && Number.isFinite(v) ? v : null);
const first = (...vs) => { for (const v of vs) if (num(v) != null) return v; return null; };
// developerFields are keyed by the fieldDescription `key`; map them to names.
function devFieldsByName(mesg, keyToName) {
  const out = {};
  for (const [key, value] of Object.entries(mesg?.developerFields ?? {})) {
    const name = keyToName.get(Number(key)) ?? `key${key}`;
    out[name] = Array.isArray(value) && value.length === 1 ? value[0] : value;
  }
  return out;
}

// --- model -------------------------------------------------------------------
function statsOf(recs) {
  const hr = recs.map((r) => r.hr).filter((v) => v != null);
  const sp = recs.map((r) => r.speed).filter((v) => v != null);
  return {
    avgHr: hr.length ? Math.round(hr.reduce((a, b) => a + b, 0) / hr.length) : null,
    maxHr: hr.length ? Math.max(...hr) : null,
    maxSpeed: sp.length ? Math.max(...sp) : null,
  };
}
// HR zone boundaries [lowZ1, highZ1, ..., highZ5] in bpm, or null.
function inferZones(m, maxHrSeen) {
  const asc = (b) => Array.isArray(b) && b.length >= 2 && b.every((v, i) => num(v) != null && (i === 0 || v > b[i - 1]));
  for (const t of m.timeInZoneMesgs ?? []) {
    if (asc(t.hrZoneHighBoundary)) return { bounds: t.hrZoneHighBoundary, source: "time-in-zone message" };
  }
  const hz = [...(m.hrZoneMesgs ?? [])].sort((a, b) => (a.messageIndex ?? 0) - (b.messageIndex ?? 0)).map((z) => z.highBpm);
  if (asc(hz)) return { bounds: hz, source: "HR zone messages" };
  const up = (m.userProfileMesgs ?? [])[0] ?? {};
  const max = first((m.zonesTargetMesgs ?? [])[0]?.maxHeartRate, up.defaultMaxHeartRate, up.defaultMaxRunningHeartRate);
  if (max != null && max > 100 && max < 240 && (maxHrSeen == null || maxHrSeen <= max * 1.1)) {
    return { bounds: [0.5, 0.6, 0.7, 0.8, 0.9, 1].map((p) => Math.round(max * p)), source: `% of max HR ${max}` };
  }
  return null;
}
function buildModel(decoded) {
  const m = decoded.messages;
  const keyToName = new Map((m.fieldDescriptionMesgs ?? []).map((d) => [d.key, asString(d.fieldName)]));
  const session = (m.sessionMesgs ?? [])[0] ?? null;
  const sDev = devFieldsByName(session, keyToName);
  const activity = (m.activityMesgs ?? [])[0] ?? null;
  const events = (m.eventMesgs ?? []).filter((e) => e.event === "timer" && Number.isFinite(ms(e.timestamp)))
    .map((e) => ({ t: ms(e.timestamp), start: e.eventType === "start" }));
  const records = (m.recordMesgs ?? []).map((r) => ({
    t: ms(r.timestamp),
    hr: num(r.heartRate),
    speed: num(first(r.enhancedSpeed, r.speed)),
    lat: num(r.positionLat) != null ? r.positionLat * SEMI_TO_DEG : null,
    lon: num(r.positionLong) != null ? r.positionLong * SEMI_TO_DEG : null,
  })).filter((r) => Number.isFinite(r.t)).sort((a, b) => a.t - b.t);
  const t0 = first(ms(session?.startTime), records[0]?.t, events[0]?.t, ms((m.fileIdMesgs ?? [])[0]?.timeCreated));
  const tEnd = first(ms(session?.timestamp), records[records.length - 1]?.t);
  // Local time offset: activity.local_timestamp is local seconds since the FIT epoch.
  let tzOffsetS = null;
  if (num(activity?.localTimestamp) != null && Number.isFinite(ms(activity?.timestamp))) {
    const off = activity.localTimestamp + FIT_EPOCH_S - ms(activity.timestamp) / 1000;
    if (Math.abs(off) <= 14 * 3600) tzOffsetS = Math.round(off / 900) * 900;
  }
  const laps = (m.lapMesgs ?? []).map((l, i) => {
    const d = devFieldsByName(l, keyToName);
    const from = ms(l.startTime), to = ms(l.timestamp);
    const st = statsOf(records.filter((r) => r.t >= from && r.t <= to));
    return {
      index: i, from, to,
      period: num(d.period), stoppage: num(d.stoppage_time),
      elapsed: num(l.totalElapsedTime), timer: num(l.totalTimerTime), distance: num(l.totalDistance),
      // Playing Time from field 10 (files after the focus-loss fix), else timer time.
      play: num(d.playing_time ?? l.totalTimerTime), sideline: num(d.sideline_time ?? null),
      avgHr: first(l.avgHeartRate, st.avgHr), maxHr: first(l.maxHeartRate, st.maxHr),
      maxSpeed: first(l.enhancedMaxSpeed, l.maxSpeed, st.maxSpeed),
    };
  });
  const all = statsOf(records);
  const periods = new Set(laps.map((l) => l.period).filter((p) => p != null));
  const numPeriods = num(sDev.num_periods);
  // ET laps: period > num_periods, whether or not et_length exists (Req 9.1).
  const hasEt = numPeriods != null && laps.some((l) => (l.period ?? l.index + 1) > numPeriods);
  // Shootout: 255 (uint8 invalid), null or missing means not played (Req 8.6).
  const pen = (v) => (num(v) != null && v !== 255 ? v : null);
  const penHome = pen(sDev.pen_home), penAway = pen(sDev.pen_away);
  const shootout = penHome != null && penAway != null ? { home: penHome, away: penAway } : null;
  const timer = num(first(session?.totalTimerTime, activity?.totalTimerTime));
  return {
    integrity: decoded.integrity, errors: decoded.errors,
    t0, tEnd, tzOffsetS,
    sport: session?.sport ?? (m.sportMesgs ?? [])[0]?.sport ?? null,
    subSport: session?.subSport ?? (m.sportMesgs ?? [])[0]?.subSport ?? null,
    position: num(sDev.position), halfLength: num(sDev.half_length), numPeriods,
    home: num(sDev.home_score), away: num(sDev.away_score), hasEt, shootout,
    timer,
    // Playing Time from field 12, else timer time; Sideline from field 13 or null (older file).
    play: num(sDev.total_playing_time ?? timer), sideline: num(sDev.total_sideline_time ?? null),
    elapsed: num(session?.totalElapsedTime),
    distance: num(session?.totalDistance),
    avgHr: first(session?.avgHeartRate, all.avgHr), maxHr: first(session?.maxHeartRate, all.maxHr),
    maxSpeed: first(session?.enhancedMaxSpeed, session?.maxSpeed, all.maxSpeed),
    calories: num(session?.totalCalories),
    laps, periodsPlayed: periods.size || laps.length, records, events,
    zones: inferZones(m, all.maxHr),
  };
}

// --- formatting --------------------------------------------------------------
const DASH = "--";
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
const pad2 = (n) => String(n).padStart(2, "0");
function fmtDuration(s) {
  if (num(s) == null) return DASH;
  const t = Math.round(s), h = Math.floor(t / 3600), mm = Math.floor((t % 3600) / 60), ss = t % 60;
  return h > 0 ? `${h}:${pad2(mm)}:${pad2(ss)}` : `${mm}:${pad2(ss)}`;
}
function unitsFor(kind) {
  return kind === "statute"
    ? { dist: (m) => m / 1609.344, distU: "mi", speed: (v) => v * 2.2369363, speedU: "mph" }
    : { dist: (m) => m / 1000, distU: "km", speed: (v) => v * 3.6, speedU: "km/h" };
}
const fmtNum = (v, digits, unit) => (num(v) == null ? DASH : `${v.toFixed(digits)}${unit ? ` ${unit}` : ""}`);
const fmtHr = (v) => (num(v) == null ? DASH : `${Math.round(v)} bpm`);
function fmtDateTime(tMs, offS) {
  if (num(tMs) == null) return DASH;
  const d = new Date(tMs + (offS ?? 0) * 1000);
  const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  let zone = "UTC";
  if (offS != null && offS !== 0) {
    const a = Math.abs(offS);
    zone = `UTC${offS < 0 ? "\u2212" : "+"}${pad2(Math.floor(a / 3600))}:${pad2(Math.floor((a % 3600) / 60))}`;
  }
  return `${days[d.getUTCDay()]} ${d.getUTCDate()} ${months[d.getUTCMonth()]} ${d.getUTCFullYear()}, ` +
    `${pad2(d.getUTCHours())}:${pad2(d.getUTCMinutes())} (${zone}${offS == null ? ", local time unknown" : ""})`;
}
const titleCase = (s) => (s ? String(s).replace(/([a-z])([A-Z])/g, "$1 $2").replace(/^./, (c) => c.toUpperCase()) : DASH);
function periodName(p, i, numPeriods) {
  const n = p ?? i + 1;
  if (numPeriods != null && n === numPeriods + 1) return "1st ET half";
  if (numPeriods != null && n === numPeriods + 2) return "2nd ET half";
  if ((numPeriods ?? 2) <= 2 && n <= 2) return n === 1 ? "1st half" : "2nd half";
  return `Period ${n}`;
}
const f1 = (v) => Math.round(v * 10) / 10;   // SVG coordinates: 1 decimal

// --- SVG charts --------------------------------------------------------------
const CW = 440, CH = 170, PL = 34, PR = 8, PT = 10, PB = 22;
function niceStep(span, targetTicks, steps) {
  for (const s of steps) if (span / s <= targetTicks) return s;
  return steps[steps.length - 1];
}
// Records split into continuous segments: a timer stop or a gap > 5 s breaks the line.
function segments(records, key, stops) {
  const out = [];
  let cur = [];
  for (let i = 0; i < records.length; i++) {
    const r = records[i];
    if (r[key] == null) continue;
    const prev = cur[cur.length - 1];
    if (prev && (r.t - prev.t > 5000 || stops.some((s) => s > prev.t && s <= r.t))) { out.push(cur); cur = []; }
    cur.push(r);
  }
  if (cur.length) out.push(cur);
  return out;
}
function lineChart(model, { key, color, label, fmtY, conv = (v) => v, zones = null, minSpan = 10 }) {
  const t0 = model.t0, t1 = Math.max(model.tEnd ?? 0, model.records[model.records.length - 1]?.t ?? 0, t0 + 1000);
  const vals = model.records.map((r) => r[key]).filter((v) => v != null).map(conv);
  let lo = Math.min(...vals), hi = Math.max(...vals);
  if (hi - lo < minSpan) { const mid = (hi + lo) / 2; lo = mid - minSpan / 2; hi = mid + minSpan / 2; }
  const padV = (hi - lo) * 0.08; lo -= padV; hi += padV;
  if (key === "speed") lo = Math.max(0, lo);
  const iw = CW - PL - PR, ih = CH - PT - PB;
  const x = (t) => PL + ((t - t0) / (t1 - t0)) * iw;
  const y = (v) => PT + (1 - (v - lo) / (hi - lo)) * ih;
  const parts = [`<rect x="${PL}" y="${PT}" width="${iw}" height="${ih}" fill="#0a0a0a" stroke="${C.line}"/>`];
  if (zones) {
    const b = zones.bounds;
    for (let k = 0; k + 1 < b.length; k++) {
      const a = Math.max(lo, b[k]), z = Math.min(hi, b[k + 1]);
      if (z <= a) continue;
      const col = ZONE_COLORS[Math.min(k, ZONE_COLORS.length - 1)];
      parts.push(`<rect class="zone" x="${PL}" y="${f1(y(z))}" width="${iw}" height="${f1(y(a) - y(z))}" fill="${col}" fill-opacity="0.18"/>`);
      parts.push(`<text x="${CW - PR - 3}" y="${f1(y(z) + 10)}" text-anchor="end" class="zl">Z${k + 1}</text>`);
    }
  }
  // Y ticks.
  const yStep = niceStep(hi - lo, 4, [1, 2, 5, 10, 20, 25, 50, 100]);
  for (let v = Math.ceil(lo / yStep) * yStep; v <= hi; v += yStep) {
    parts.push(`<line x1="${PL}" x2="${PL + iw}" y1="${f1(y(v))}" y2="${f1(y(v))}" stroke="#222"/>`,
      `<text x="${PL - 4}" y="${f1(y(v) + 3.5)}" text-anchor="end" class="ax">${esc(fmtY(v))}</text>`);
  }
  // X ticks (minutes since the start).
  const spanS = (t1 - t0) / 1000;
  const xStep = niceStep(spanS, 6, [15, 30, 60, 120, 300, 600, 900, 1800, 3600]);
  for (let s = 0; s <= spanS; s += xStep) {
    const tx = f1(x(t0 + s * 1000));
    parts.push(`<text x="${tx}" y="${CH - 6}" text-anchor="middle" class="ax">${esc(xStep < 60 ? fmtDuration(s) : `${Math.round(s / 60)}'`)}</text>`);
  }
  // Timer stop/start markers and lap boundaries.
  for (const e of model.events) {
    if (e.t < t0 || e.t > t1) continue;
    parts.push(`<line class="ev" x1="${f1(x(e.t))}" x2="${f1(x(e.t))}" y1="${PT}" y2="${PT + ih}" stroke="${e.start ? C.green : C.amber}" stroke-opacity="0.55" stroke-dasharray="${e.start ? "2 3" : "4 2"}"/>`);
  }
  for (const l of model.laps.slice(1)) {
    if (num(l.from) == null || l.from < t0 || l.from > t1) continue;
    parts.push(`<line class="lapb" x1="${f1(x(l.from))}" x2="${f1(x(l.from))}" y1="${PT}" y2="${PT + ih}" stroke="#fff" stroke-width="1.5" stroke-opacity="0.8"/>`,
      `<text x="${f1(x(l.from) + 3)}" y="${PT + 10}" class="ax">P${esc(l.period ?? l.index + 1)}</text>`);
  }
  const stops = model.events.filter((e) => !e.start).map((e) => e.t);
  for (const seg of segments(model.records, key, stops)) {
    const pts = seg.map((r) => `${f1(x(r.t))},${f1(y(conv(r[key])))}`).join(" ");
    parts.push(seg.length === 1
      ? `<circle cx="${pts.split(",")[0]}" cy="${pts.split(",")[1]}" r="1.8" fill="${color}"/>`
      : `<polyline points="${pts}" fill="none" stroke="${color}" stroke-width="1.6" stroke-linejoin="round"/>`);
  }
  return `<svg class="chart" viewBox="0 0 ${CW} ${CH}" role="img" aria-label="${esc(label)}">${parts.join("")}</svg>`;
}
function routeSvg(model) {
  const pts = model.records.filter((r) => r.lat != null && r.lon != null);
  if (pts.length < 2) return `<p class="empty">No GPS track recorded</p>`;
  const W = 440, H = 300, P = 16;
  const lat0 = pts.reduce((a, r) => a + r.lat, 0) / pts.length;
  const k = Math.cos((lat0 * Math.PI) / 180);   // 1:1 aspect: shrink longitude by cos(lat)
  const xs = pts.map((r) => r.lon * k), ys = pts.map((r) => r.lat);
  const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys);
  const minSpan = 20 / 111320;   // never zoom in past ~20 m across (a player standing still)
  const scale = Math.min((W - 2 * P) / Math.max(maxX - minX, minSpan), (H - 2 * P) / Math.max(maxY - minY, minSpan));
  const ox = (W - (maxX - minX) * scale) / 2, oy = (H - (maxY - minY) * scale) / 2;
  const px = (r) => f1(ox + (r.lon * k - minX) * scale), py = (r) => f1(oy + (maxY - r.lat) * scale);
  const stops = model.events.filter((e) => !e.start).map((e) => e.t);
  const lines = segments(pts, "lat", stops).filter((s) => s.length > 1)
    .map((s) => `<polyline points="${s.map((r) => `${px(r)},${py(r)}`).join(" ")}" fill="none" stroke="${C.green}" stroke-width="1.6" stroke-opacity="0.85" stroke-linejoin="round" stroke-linecap="round"/>`);
  // Scale bar: metres per pixel from degrees of latitude (~111,320 m each).
  const mPerPx = 111320 / scale;
  const barM = [5, 10, 20, 25, 50, 100, 200, 500, 1000].find((v) => v / mPerPx >= 50) ?? 1000;
  const barPx = f1(barM / mPerPx);
  const a = pts[0], b = pts[pts.length - 1];
  return `<svg class="route" viewBox="0 0 ${W} ${H}" role="img" aria-label="Route of ${pts.length} GPS points">` +
    `<rect x="0.5" y="0.5" width="${W - 1}" height="${H - 1}" rx="8" fill="#06120b" stroke="${C.green}" stroke-opacity="0.35"/>` +
    lines.join("") +
    `<circle cx="${px(a)}" cy="${py(a)}" r="4" fill="${C.green}"><title>Start</title></circle>` +
    `<circle cx="${px(b)}" cy="${py(b)}" r="4" fill="${C.bg}" stroke="#fff" stroke-width="1.5"><title>End</title></circle>` +
    `<line x1="12" x2="${f1(12 + Number(barPx))}" y1="${H - 12}" y2="${H - 12}" stroke="${C.dim}" stroke-width="2"/>` +
    `<text x="12" y="${H - 17}" class="ax">${esc(barM >= 1000 ? `${barM / 1000} km` : `${barM} m`)}</text>` +
    `</svg><p class="note">${esc(pts.length)} GPS points. Green dot: start, white ring: end. North is up.</p>`;
}

// --- HTML --------------------------------------------------------------------
const CSS = `
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;background:${C.bg};color:${C.text};font:15px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;-webkit-text-size-adjust:100%}
main{max-width:480px;margin:0 auto;padding:16px 12px 32px}
h1{font-size:22px;margin:0 0 2px;letter-spacing:.2px}
h2{font-size:13px;text-transform:uppercase;letter-spacing:1.2px;color:${C.green};margin:26px 0 10px;font-weight:600}
.sub{color:${C.dim};font-size:14px}
.warn{background:#2a1c00;border:1px solid ${C.amber};color:${C.amber};border-radius:8px;padding:8px 10px;margin:12px 0;font-size:13px}
.board{display:flex;align-items:stretch;justify-content:center;gap:8px;margin:16px 0 6px}
.pill{flex:1;border-radius:14px;padding:10px 8px;text-align:center}
.pill .t{font-size:12px;text-transform:uppercase;letter-spacing:1px;opacity:.85}
.pill .s{font-size:44px;font-weight:700;line-height:1.05;font-variant-numeric:tabular-nums}
.home{background:${C.home}}.away{background:${C.away}}
.vs{align-self:center;color:${C.dim};font-size:14px}
.meta{display:flex;flex-wrap:wrap;gap:6px;margin-top:12px}
.tag{background:${C.card};border:1px solid ${C.line};border-radius:999px;padding:3px 10px;font-size:13px;color:#ddd}
.tag b{color:${C.text};font-weight:600}
.grid{display:grid;grid-template-columns:repeat(2,1fr);gap:8px}
.stat{background:${C.card};border:1px solid ${C.line};border-radius:10px;padding:9px 11px}
.stat .k{font-size:12px;color:${C.dim}}
.stat .v{font-size:20px;font-weight:600;font-variant-numeric:tabular-nums}
.stat.main{grid-column:span 2;border-color:${C.green}}
.stat.main .v{font-size:30px;color:${C.green}}
.half{background:${C.card};border:1px solid ${C.line};border-radius:12px;padding:10px 12px;margin-bottom:10px}
.half h3{margin:0 0 6px;font-size:16px;display:flex;justify-content:space-between;align-items:baseline}
.half h3 span{font-size:13px;color:${C.dim};font-weight:400}
.row{display:grid;grid-template-columns:7.5em 1fr 5.5em;align-items:center;gap:8px;font-size:13px;padding:2px 0}
.row .k{color:${C.dim}}.row .v{text-align:right;font-variant-numeric:tabular-nums}
.bar{height:6px;background:#1d1d1d;border-radius:3px;overflow:hidden}
.bar i{display:block;height:100%;background:${C.green};border-radius:3px}
.bar.st i{background:${C.amber}}
.row.nobar{grid-template-columns:7.5em 1fr}
svg{display:block;width:100%;height:auto}
svg text{font-size:10px;fill:${C.dim}}
svg .zl{font-size:9px;fill:#bbb}
.legend{display:flex;flex-wrap:wrap;gap:10px;font-size:12px;color:${C.dim};margin-top:6px}
.legend i{display:inline-block;width:14px;height:0;border-top:2px dashed;vertical-align:middle;margin-right:4px}
.empty{background:#06120b;border:1px dashed #1f4a30;border-radius:8px;color:${C.dim};text-align:center;padding:30px 10px;margin:0}
.note{font-size:12px;color:${C.dim};margin:6px 0 0}
footer{margin-top:28px;border-top:1px solid ${C.line};padding-top:12px;font-size:12px;color:${C.dim}}
footer .file{word-break:break-all;color:#ccc}
.chk{list-style:none;padding:0;margin:8px 0 0}
.chk li{display:grid;grid-template-columns:3.2em 1fr;gap:6px;padding:2px 0;word-break:break-word}
.chk .PASS{color:${C.green}}.chk .FAIL{color:#ff5050}.chk .INFO{color:${C.dim}}
.chk .s{font-weight:700}
`;
function statCard(k, v, cls = "") {
  return `<div class="stat${cls ? ` ${cls}` : ""}"><div class="k">${esc(k)}</div><div class="v">${esc(v)}</div></div>`;
}
function halvesHtml(model, u) {
  if (model.laps.length === 0) return `<p class="empty">No laps recorded</p>`;
  const bars = model.laps.length > 1;
  const metrics = [
    { k: "Duration", get: (l) => l.elapsed, fmt: fmtDuration },
    { k: "Stoppage", get: (l) => l.stoppage, fmt: fmtDuration, cls: "st" },
    { k: "Playing time", get: (l) => l.play, fmt: fmtDuration },
    // Sideline row only for files with the time fields, so older files render as before.
    ...(model.laps.some((l) => l.sideline != null) ? [{ k: "Sideline", get: (l) => l.sideline, fmt: fmtDuration }] : []),
    { k: "Distance", get: (l) => (l.distance == null ? null : u.dist(l.distance)), fmt: (v) => fmtNum(v, 2, u.distU) },
    { k: "Avg HR", get: (l) => l.avgHr, fmt: fmtHr },
    { k: "Max HR", get: (l) => l.maxHr, fmt: fmtHr },
    { k: "Max speed", get: (l) => (l.maxSpeed == null ? null : u.speed(l.maxSpeed)), fmt: (v) => fmtNum(v, 1, u.speedU) },
  ];
  const maxOf = metrics.map((mt) => Math.max(0, ...model.laps.map((l) => num(mt.get(l)) ?? 0)));
  return model.laps.map((l) => {
    const rows = metrics.map((mt, j) => {
      const v = num(mt.get(l));
      if (!bars) return `<div class="row nobar"><span class="k">${esc(mt.k)}</span><span class="v">${esc(mt.fmt(v))}</span></div>`;
      const pct = v != null && maxOf[j] > 0 ? Math.round((v / maxOf[j]) * 100) : 0;
      return `<div class="row"><span class="k">${esc(mt.k)}</span><span class="bar${mt.cls ? ` ${mt.cls}` : ""}"><i style="width:${pct}%"></i></span><span class="v">${esc(mt.fmt(v))}</span></div>`;
    }).join("");
    const span = num(l.from) != null && num(l.to) != null && num(model.t0) != null
      ? `${fmtDuration((l.from - model.t0) / 1000)} \u2013 ${fmtDuration((l.to - model.t0) / 1000)}` : "";
    return `<section class="half" data-lap="${esc(l.index + 1)}"><h3>${esc(periodName(l.period, l.index, model.numPeriods))}<span>${esc(span)}</span></h3>${rows}</section>`;
  }).join("") + (bars ? `<p class="note">Bars compare the ${esc(model.laps.length)} periods; the longest bar is the larger value.</p>` : "");
}
function chartLegend(model, zones) {
  const items = [];
  if (model.events.some((e) => !e.start)) items.push(`<span><i style="border-color:${C.amber}"></i>timer stop</span>`);
  if (model.events.some((e) => e.start)) items.push(`<span><i style="border-color:${C.green};border-top-style:dotted"></i>timer start</span>`);
  if (model.laps.length > 1) items.push(`<span><i style="border-color:#fff;border-top-style:solid"></i>new period</span>`);
  if (zones) items.push(`<span>zones: ${esc(zones.source)}</span>`);
  return items.length ? `<div class="legend">${items.join("")}</div>` : "";
}
function renderReport(model, { units = "metric", fileName = "", check = null } = {}) {
  const u = unitsFor(units);
  const out = [];
  out.push(`<!doctype html><html lang="en"><head><meta charset="utf-8">`,
    `<meta name="viewport" content="width=device-width,initial-scale=1">`,
    `<meta name="referrer" content="no-referrer">`,
    `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">`,
    `<title>${esc(`Futbol match \u2013 ${fmtDateTime(model.t0, model.tzOffsetS)}`)}</title><style>${CSS}</style></head><body><main>`);
  // Header.
  out.push(`<header id="header"><h1>Futbol match</h1><div class="sub">${esc(fmtDateTime(model.t0, model.tzOffsetS))}</div>`);
  if (!model.integrity || model.errors.length) {
    out.push(`<div class="warn">This FIT file did not pass the integrity check; the report shows what could be decoded.</div>`);
  }
  if (model.home != null || model.away != null) {
    out.push(`<div class="board" id="scoreboard"><div class="pill home"><div class="t">Home</div><div class="s">${esc(model.home ?? DASH)}</div></div>`,
      `<div class="vs">\u2013</div><div class="pill away"><div class="t">Away</div><div class="s">${esc(model.away ?? DASH)}</div></div></div>`);
  }
  // Shootout Score after the scoreboard, or on its own without home_score (Req 9.3).
  // Inline style so the shared CSS (and regulation-only HTML) stays unchanged.
  if (model.shootout) {
    out.push(`<div class="sub" id="shootout" style="text-align:center">${esc(`(${model.shootout.home}-${model.shootout.away} pen)`)}</div>`);
  }
  const sport = model.sport ? `${titleCase(model.sport)}${model.subSport && model.subSport !== "generic" ? ` (${titleCase(model.subSport)})` : ""}` : DASH;
  const pos = model.position != null ? POSITIONS[model.position] ?? `#${model.position}` : DASH;
  const halves = model.hasEt ? `${model.numPeriods} + ET`   // Req 9.2
    : `${model.periodsPlayed}${model.numPeriods != null ? ` of ${model.numPeriods}` : ""}`;
  out.push(`<div class="meta"><span class="tag">Sport <b>${esc(sport)}</b></span><span class="tag">Position <b>${esc(pos)}</b></span>`,
    `<span class="tag">Half length <b>${esc(model.halfLength != null ? `${model.halfLength} min` : DASH)}</b></span>`,
    `<span class="tag">Halves played <b>${esc(halves)}</b></span></div></header>`);
  // Totals.
  out.push(`<section id="totals"><h2>Totals</h2><div class="grid">`,
    statCard("Playing time", fmtDuration(model.play), "main"),
    ...(model.sideline != null ? [statCard("Sideline", fmtDuration(model.sideline))] : []),
    statCard("Elapsed", fmtDuration(model.elapsed)),
    statCard("Distance", fmtNum(model.distance == null ? null : u.dist(model.distance), 2, u.distU)),
    statCard("Avg HR", fmtHr(model.avgHr)),
    statCard("Max HR", fmtHr(model.maxHr)),
    statCard("Max speed", fmtNum(model.maxSpeed == null ? null : u.speed(model.maxSpeed), 1, u.speedU)),
    statCard("Calories", model.calories == null ? DASH : `${Math.round(model.calories)} kcal`),
    `</div></section>`);
  // Halves.
  out.push(`<section id="halves"><h2>Halves</h2>${halvesHtml(model, u)}</section>`);
  // Route.
  out.push(`<section id="route"><h2>Route</h2>${routeSvg(model)}</section>`);
  // Heart rate.
  const hasHr = model.records.some((r) => r.hr != null);
  out.push(`<section id="heart-rate"><h2>Heart rate</h2>`,
    hasHr ? lineChart(model, { key: "hr", color: "#ff4d4d", label: "Heart rate over time", fmtY: (v) => String(Math.round(v)), zones: model.zones, minSpan: 20 }) + chartLegend(model, model.zones)
      : `<p class="empty">No heart rate recorded</p>`, `</section>`);
  // Speed.
  if (model.records.some((r) => r.speed != null)) {
    out.push(`<section id="speed"><h2>Speed (${esc(u.speedU)})</h2>`,
      lineChart(model, { key: "speed", color: C.green, label: "Speed over time", conv: u.speed, fmtY: (v) => (Math.round(v * 10) / 10).toString(), minSpan: 2 }),
      chartLegend(model, null), `</section>`);
  }
  // Footer.
  out.push(`<footer id="footer"><div>File: <span class="file">${esc(fileName || DASH)}</span></div>`);
  if (check == null) out.push(`<div>FIT check: not run</div>`);
  else if (check.error) out.push(`<div>FIT check unavailable: ${esc(check.error)}</div>`);
  else {
    const fails = check.lines.filter((l) => l.status === "FAIL").length;
    out.push(`<div id="fit-check">FIT check: ${esc(fails === 0 ? "all checks passed" : `${fails} check(s) failed`)}</div><ul class="chk">`,
      ...check.lines.map((l) => `<li><span class="s ${l.status}">${esc(l.status)}</span><span>${esc(l.name)}: ${esc(l.reason)}</span></li>`), `</ul>`);
  }
  out.push(`<p class="note">Generated offline by tools/match-report. Units: ${esc(units)}.</p></footer></main></body></html>\n`);
  return out.join("");
}

// FIT check: check.mjs exports nothing (it runs main() on import), so spawn it.
function runFitCheck(file) {
  const r = spawnSync(process.execPath, [FIT_CHECK, file], { encoding: "utf8", timeout: 60000 });
  if (r.error) return { error: r.error.message, lines: [] };
  const lines = [];
  for (const line of (r.stdout ?? "").split("\n")) {
    const mm = /^(PASS|FAIL|INFO)\s+([^:]+):\s?(.*)$/.exec(line);
    if (mm) lines.push({ status: mm[1], name: mm[2], reason: mm[3] });
  }
  if (lines.length === 0) return { error: `no results (exit ${r.status}): ${(r.stderr || r.stdout || "").trim().slice(0, 300)}`, lines };
  return { lines, exitCode: r.status };
}

// --- self-test ---------------------------------------------------------------
const SCHEMA = { period: [0, 2, "lap"], stoppage_time: [1, 132, "lap"], half_length: [2, 2], num_periods: [3, 2],
  position: [4, 2], home_score: [5, 2], away_score: [6, 2] };   // name: [id, FIT base type]
// Knockout fields, written only when Knockout At Kickoff was on: name: [id, base type, units].
const KO_SCHEMA = { et_length: [7, 2, "min"], pen_home: [8, 2, ""], pen_away: [9, 2, ""] };
const NO_PEN = 255;   // uint8 invalid: Shootout not played
// Two halves on a pitch near 49.5N with HR, speed and GPS, like the watch writes.
// et: number of ET halves played (laps 3, 4). knockout: { etLength, pen: [h, a] | null }
// writes fields 7..9; without it they are absent (Knockout turned on after kickoff).
// timeFields writes fields 10..13 like the watch after the focus-loss fix: the timer
// runs through the Breaks (one start, one stop), each lap closes at the next kickoff
// and the Break has records without GPS. The 1st half has 15 s of Sideline time.
const TIME_SCHEMA = { playing_time: [10, 132], sideline_time: [11, 132], total_playing_time: [12, 132], total_sideline_time: [13, 132] };
function encodeSynthetic({ score = true, gps = true, played = 2, maxHr = 190, et = 0, knockout = null, timeFields = false } = {}) {
  const devId = { developerDataIndex: 0, applicationId: Array(16).fill(0).map((_, i) => i + 1) };
  const enc = new Encoder();
  const start = new Date("2026-01-10T10:00:00Z");
  const at = (s) => new Date(start.getTime() + s * 1000);
  const w = (n, mesg) => enc.onMesg(n, mesg);
  w(Profile.MesgNum.FILE_ID, { type: "activity", manufacturer: "development", product: 1, timeCreated: start });
  w(Profile.MesgNum.DEVELOPER_DATA_ID, devId);
  if (maxHr) w(Profile.MesgNum.ZONES_TARGET, { maxHeartRate: maxHr, hrCalcType: "percentMaxHr" });
  for (const [name, [id, type]] of Object.entries(SCHEMA)) {
    if (!score && name.endsWith("_score")) continue;
    const desc = { developerDataIndex: 0, fieldDefinitionNumber: id, fitBaseTypeId: type, fieldName: name, units: "" };
    w(Profile.MesgNum.FIELD_DESCRIPTION, desc);
    enc.addDeveloperField(name, devId, desc);
  }
  if (knockout) {
    for (const [name, [id, type, units]] of Object.entries(KO_SCHEMA)) {
      const desc = { developerDataIndex: 0, fieldDefinitionNumber: id, fitBaseTypeId: type, fieldName: name, units };
      w(Profile.MesgNum.FIELD_DESCRIPTION, desc);
      enc.addDeveloperField(name, devId, desc);
    }
  }
  if (timeFields) {
    for (const [name, [id, type]] of Object.entries(TIME_SCHEMA)) {
      const desc = { developerDataIndex: 0, fieldDefinitionNumber: id, fitBaseTypeId: type, fieldName: name, units: "s" };
      w(Profile.MesgNum.FIELD_DESCRIPTION, desc);
      enc.addDeveloperField(name, devId, desc);
    }
  }
  const halves = [[0, 300, 1, 12], [420, 720, 2, 45]].slice(0, played)
    .concat([[840, 990, 3, 5], [1050, 1200, 4, 20]].slice(0, et));
  const end = halves[halves.length - 1][1];
  let dist = 0, timer = 0, totalPlay = 0, totalSide = 0;
  const lat0 = 49.5, lon0 = 8.4, mLat = 1 / 111320, mLon = 1 / (111320 * Math.cos((lat0 * Math.PI) / 180));
  const semi = (deg) => Math.round(deg / SEMI_TO_DEG);
  for (const [hi, [from, to, period, stoppage]] of halves.entries()) {
    const lapEnd = timeFields && hi + 1 < halves.length ? halves[hi + 1][0] : to;
    if (!timeFields || hi === 0) w(Profile.MesgNum.EVENT, { timestamp: at(from), event: "timer", eventType: "start" });
    const lapStartDist = dist;
    let lapMaxHr = 0, lapHrSum = 0, lapMaxSp = 0;
    for (let s = from; s < lapEnd; s++) {
      const speed = 2 + 2 * Math.sin(s / 17) ** 2 + (s % 60 < 6 ? 3 : 0);
      const hr = Math.round(130 + 30 * Math.sin(s / 40) + (period === 2 ? 8 : 0));
      dist += speed;
      // An ellipse-ish run around a 100 x 60 m pitch.
      const a = s / 45;
      const rec = { timestamp: at(s), heartRate: hr, enhancedSpeed: speed, distance: dist };
      if (gps && s < to) Object.assign(rec, { positionLat: semi(lat0 + 28 * Math.sin(a) * mLat), positionLong: semi(lon0 + 48 * Math.cos(a * 1.3) * mLon) });
      w(Profile.MesgNum.RECORD, rec);
      lapMaxHr = Math.max(lapMaxHr, hr); lapHrSum += hr; lapMaxSp = Math.max(lapMaxSp, speed);
    }
    if (!timeFields || hi + 1 === halves.length) w(Profile.MesgNum.EVENT, { timestamp: at(lapEnd), event: "timer", eventType: "stopAll" });
    timer += lapEnd - from;
    const lapDev = { period, stoppage_time: stoppage };
    if (timeFields) {
      const side = hi === 0 ? 15 : 0;
      Object.assign(lapDev, { playing_time: to - from - side, sideline_time: side });
      totalPlay += to - from - side; totalSide += side;
    }
    w(Profile.MesgNum.LAP, {
      timestamp: at(lapEnd), startTime: at(from),
      totalElapsedTime: timeFields ? lapEnd - from : to - from + stoppage / 10, totalTimerTime: lapEnd - from,
      totalDistance: dist - lapStartDist, avgHeartRate: Math.round(lapHrSum / (lapEnd - from)), maxHeartRate: lapMaxHr,
      enhancedMaxSpeed: lapMaxSp, sport: "soccer", developerFields: lapDev,
    });
  }
  const sessionDev = { half_length: 45, num_periods: 2, position: 3 };
  if (score) Object.assign(sessionDev, { home_score: 2, away_score: 1 });
  if (timeFields) Object.assign(sessionDev, { total_playing_time: totalPlay, total_sideline_time: totalSide });
  if (knockout) {
    Object.assign(sessionDev, { et_length: knockout.etLength ?? 0,
      pen_home: knockout.pen ? knockout.pen[0] : NO_PEN, pen_away: knockout.pen ? knockout.pen[1] : NO_PEN });
  }
  w(Profile.MesgNum.SESSION, {
    timestamp: at(end), startTime: start, totalElapsedTime: end, totalTimerTime: timer, totalDistance: dist,
    avgHeartRate: 140, maxHeartRate: 168, enhancedMaxSpeed: 7, totalCalories: 95,
    sport: "soccer", subSport: "generic", numLaps: halves.length, firstLapIndex: 0, developerFields: sessionDev,
  });
  w(Profile.MesgNum.ACTIVITY, { timestamp: at(end), totalTimerTime: timer, numSessions: 1, type: "manual",
    localTimestamp: Math.round(at(end).getTime() / 1000) - FIT_EPOCH_S + 3600 });
  return enc.close();
}
function selfTest(outPath) {
  const dir = mkdtempSync(join(tmpdir(), "match-report-"));
  let bad = 0;
  const expect = (title, ok, detail = "") => {
    if (!ok) bad++;
    console.log(`${ok ? "PASS" : "FAIL"}  self-test ${title}${!ok && detail ? `: ${detail}` : ""}`);
  };
  try {
    const render = (fileOpts, opts = {}) => {
      const bytes = encodeSynthetic(fileOpts);
      const fit = join(dir, opts.name ?? "synthetic.fit");
      writeFileSync(fit, bytes);
      const html = renderReport(buildModel(decode(bytes)), { units: opts.units, fileName: basename(fit), check: runFitCheck(fit) });
      return html;
    };
    const html = render({});
    const count = (re) => (html.match(re) ?? []).length;
    for (const id of ["header", "scoreboard", "totals", "halves", "route", "heart-rate", "speed", "footer", "fit-check"]) {
      expect(`section #${id}`, html.includes(`id="${id}"`));
    }
    expect("title and date", html.includes("<h1>Futbol match</h1>") && html.includes("Sat 10 Jan 2026, 11:00 (UTC+01:00)"));
    expect("scoreboard 2-1", /class="pill home">.*?class="s">2<.*?class="pill away">.*?class="s">1</.test(html));
    expect("position MID, 45 min, 2 of 2", html.includes("<b>MID</b>") && html.includes("<b>45 min</b>") && html.includes("<b>2 of 2</b>"));
    expect("two half cards", count(/class="half"/g) === 2 && html.includes("1st half") && html.includes("2nd half"));
    expect("comparison bars", count(/class="bar/g) === 14);
    expect("stoppage 0:12 and 0:45", html.includes(">0:12<") && html.includes(">0:45<"));
    expect("playing time 10:00", html.includes(">10:00<"));
    expect("route polyline", /<svg class="route"[^]*?<polyline/.test(html) && !html.includes("No GPS track recorded"));
    expect("HR zone bands", count(/class="zone"/g) >= 2);
    const hrPart = html.slice(html.indexOf('id="heart-rate"'), html.indexOf('id="speed"'));
    expect("HR timer + lap markers", (hrPart.match(/class="ev"/g) ?? []).length === 4 && (hrPart.match(/class="lapb"/g) ?? []).length === 1);
    expect("km units", html.includes(" km<") && html.includes("km/h"));
    expect("FIT check lines", html.includes("all checks passed") && count(/class="s PASS"/g) >= 6);
    expect("no scripts or external URLs", !/<script|https?:\/\/|@import|url\(/i.test(html));
    if (outPath) { writeFileSync(outPath, html, { mode: 0o600 }); console.log(`        sample report: ${outPath}`); }

    const noGps = render({ gps: false, score: false, maxHr: 0 }, { units: "statute" });
    expect("no GPS message", noGps.includes("No GPS track recorded") && !noGps.includes('class="route"'));
    expect("no scoreboard without score", !noGps.includes('id="scoreboard"'));
    expect("no zones without max HR", !noGps.includes('class="zone"'));
    expect("statute units", noGps.includes(" mi<") && noGps.includes("mph"));

    const one = render({ played: 1 });
    expect("one period: 1 of 2, no bars", one.includes("<b>1 of 2</b>") && !one.includes('class="bar') && one.includes('class="row nobar"'));

    const evil = render({}, { name: `<img src=x onerror=alert(1)>".fit` });
    expect("file name escaped", evil.includes("&lt;img src=x onerror=alert(1)&gt;&quot;.fit") && !evil.includes("<img"));

    // Req 9.4: regulation-only without the new fields is byte-identical to the stored
    // golden (rendered before the ET change). check: null keeps fit-check's output
    // out of the comparison; the page has no wall-clock content.
    const golden = readFileSync(join(HERE, "test", "regulation.golden.html"), "utf8");
    const reg = renderReport(buildModel(decode(encodeSynthetic({}))), { units: "metric", fileName: "synthetic.fit", check: null });
    expect("regulation-only HTML matches golden", reg === golden,
      `length ${reg.length} vs ${golden.length}, first diff at ${[...reg].findIndex((c, i) => c !== golden[i])}`);
    expect("regulation-only: no ET, no shootout", !reg.includes("ET half") && !reg.includes("+ ET") && !reg.includes('id="shootout"'));

    // Req 9.1, 9.2: ET with knockout fields, Shootout not played (pen_* = 255).
    const etHtml = render({ et: 2, knockout: { etLength: 15, pen: null } }, { name: "et.fit" });
    expect("ET: four period cards named", (etHtml.match(/class="half"/g) ?? []).length === 4 && etHtml.includes("1st half")
      && etHtml.includes("2nd half") && etHtml.includes(">1st ET half<") && etHtml.includes(">2nd ET half<"));
    expect("ET: periods line 2 + ET", etHtml.includes("<b>2 + ET</b>") && !etHtml.includes(" of 2</b>"));
    expect("ET: pen 255 means no shootout", !etHtml.includes('id="shootout"') && !etHtml.includes(" pen)"));
    expect("ET: FIT check passes", etHtml.includes("all checks passed"));

    // Req 9.3: ET and Shootout, with and without home_score.
    const pens = render({ et: 2, knockout: { etLength: 15, pen: [4, 3] } }, { name: "et-pens.fit" });
    expect("ET + shootout: (4-3 pen) after scoreboard",
      /id="scoreboard"[^]*?<\/div><\/div><\/div><div class="sub" id="shootout"[^>]*>\(4-3 pen\)<\/div>/.test(pens));
    expect("ET + shootout: FIT check passes", pens.includes("all checks passed") && pens.includes("<b>2 + ET</b>"));
    const pensOnly = render({ score: false, et: 2, knockout: { etLength: 15, pen: [4, 3] } }, { name: "pens-noscore.fit" });
    expect("shootout alone without home_score", !pensOnly.includes('id="scoreboard"') && pensOnly.includes(">(4-3 pen)<"));

    // Req 9.1: ET laps without the new fields (Knockout turned on after kickoff).
    const etBare = render({ et: 2 }, { name: "et-bare.fit" });
    expect("ET laps without new fields: named, 2 + ET", etBare.includes(">1st ET half<") && etBare.includes(">2nd ET half<")
      && etBare.includes("<b>2 + ET</b>") && !etBare.includes('id="shootout"'));
    expect("ET laps without new fields: FIT check passes", etBare.includes("all checks passed"));

    // Req 2.14, 3.5: Playing Time from fields 10..13, Sideline shown only when present.
    expect("older file: no Sideline card or row", !html.includes(">Sideline<") && !reg.includes(">Sideline<"));
    const tf = render({ timeFields: true }, { name: "time-fields.fit" });
    const totals = tf.slice(tf.indexOf('id="totals"'), tf.indexOf('id="halves"'));
    const cards = tf.slice(tf.indexOf('id="halves"'), tf.indexOf('id="route"')).split('class="half"').slice(1);
    const rowVal = (card, k) => (new RegExp(`<span class="k">${k}</span>(?:<span class="bar[^"]*"><i[^>]*></i></span>)?<span class="v">([^<]*)<`).exec(card) ?? [])[1];
    expect("time fields: Playing time card = total_playing_time 9:45, not timer 12:00",
      /class="stat main"><div class="k">Playing time<\/div><div class="v">9:45</.test(totals));
    expect("time fields: Sideline card 0:15", totals.includes('<div class="k">Sideline</div><div class="v">0:15</div>'));
    expect("time fields: per-Period Playing time 4:45 / 5:00, not timer 7:00",
      cards.length === 2 && rowVal(cards[0], "Playing time") === "4:45" && rowVal(cards[1], "Playing time") === "5:00");
    expect("time fields: per-Period Sideline 0:15 / 0:00",
      rowVal(cards[0], "Sideline") === "0:15" && rowVal(cards[1], "Sideline") === "0:00");
    const tfHr = tf.slice(tf.indexOf('id="heart-rate"'), tf.indexOf('id="speed"'));
    expect("time fields: timer markers kept (1 start, 1 stop)", (tfHr.match(/class="ev"/g) ?? []).length === 2
      && (tfHr.match(/class="lapb"/g) ?? []).length === 1);
    expect("time fields: FIT check passes", tf.includes("all checks passed"));

    const empty = renderReport(buildModel({ messages: {}, errors: ["not a FIT file"], integrity: false }), { fileName: "x.fit" });
    expect("empty file renders dashes", empty.includes("--") && empty.includes("class=\"warn\"") && empty.includes("No GPS track recorded"));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
  console.log(bad === 0 ? "\nSelf-test passed." : `\nSelf-test: ${bad} case(s) failed.`);
  return bad;
}

function main() {
  let opts;
  try {
    opts = parseArgs(process.argv.slice(2));
  } catch (e) {
    if (!(e instanceof UsageError)) throw e;
    if (e.message) console.error(`error: ${e.message}\n`);
    console.error(USAGE);
    return e.message ? 2 : 0;
  }
  if (opts.selfTest) return selfTest(opts.out) === 0 ? 0 : 1;
  let bytes;
  try {
    bytes = readFileSync(opts.file);
  } catch (e) {
    console.error(`error: cannot read ${opts.file}: ${e.code ?? e.message}`);
    return 2;
  }
  let decoded;
  try {
    decoded = decode(bytes);
  } catch (e) {
    console.error(`error: cannot decode ${opts.file}: ${e.message}`);
    return 2;
  }
  if (Object.keys(decoded.messages).length === 0) {
    console.error(`error: ${opts.file}: ${decoded.errors.map(String).join("; ") || "no messages"}`);
    return 2;
  }
  if (!decoded.integrity || decoded.errors.length) console.error(`warning: ${opts.file} failed the integrity check; rendering what decoded`);
  const out = opts.out ?? join(dirname(opts.file), `${basename(opts.file, extname(opts.file))}.html`);
  const html = renderReport(buildModel(decoded), { units: opts.units, fileName: basename(opts.file), check: runFitCheck(opts.file) });
  try {
    writeFileSync(out, html, { mode: 0o600 });   // GPS tracks: private to you
  } catch (e) {
    console.error(`error: cannot write ${out}: ${e.code ?? e.message}`);
    return 2;
  }
  console.log(`Match report: ${out} (${html.length} bytes)`);
  return 0;
}
process.exitCode = main();
