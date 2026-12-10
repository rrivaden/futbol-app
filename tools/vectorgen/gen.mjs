#!/usr/bin/env node
// Vector_Generator (task 2.2, Requirements 11.3, 11.6; design "Behaviour_Vector
// format" and "Generated Monkey C tests").
//
//   node tools/vectorgen/gen.mjs                 validate shared/vectors/*.json and
//                                                write garmin/test/Vec<Name>Test.mc
//   node tools/vectorgen/gen.mjs --check         validate only, write nothing
//   node tools/vectorgen/gen.mjs --check-records validate shared/fixtures/match-record/
//                                                against shared/schema/match-record.schema.json
//   node tools/vectorgen/gen.mjs --self-test     generate from tools/vectorgen/test/vectors/
//                                                and compare with test/expected/ byte for byte
// Options: --vectors <dir>, --out <dir>, --schema <file>, --records <dir>,
// --record-schema <file> (paths relative to the repository root or absolute).
//
// Exit codes: 0 ok, 1 a vector, fixture or self-test check failed, 2 usage error.
// Every failure names the file and the JSON pointer; nothing is skipped silently
// (Requirement 11.6). Vectors whose targets exclude garmin, and the kinds that
// exist only in the new Cores (present, settingsPush, liveStatus, heatMap), are
// validated but generate no Monkey C.
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, unlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import Ajv2020 from "ajv/dist/2020.js";

const TOOL_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(TOOL_DIR, "../..");
const DEFAULTS = {
  vectors: "shared/vectors",
  out: "garmin/test",
  schema: "shared/vectors/vector.schema.json",
  records: "shared/fixtures/match-record",
  recordSchema: "shared/schema/match-record.schema.json",
};
// A match vector with more than STEP_CHUNK steps, or a table with more than
// CASE_CHUNK cases, is split into several (:test) functions so each stays under
// the simulator watchdog. A later part replays the earlier steps without checks.
export const STEP_CHUNK = 40;
export const CASE_CHUNK = 40;
const SCHEMA_FILE_NAME = "vector.schema.json";
const FILE_NAME_RE = /^[a-z0-9]+(-[a-z0-9]+)*\.json$/;
const STALE_RE = /^Vec.*Test\.mc$/;
const NEW_CORE_KINDS = new Set(["present", "settingsPush", "liveStatus", "heatMap"]);
const INT32_MIN = -2147483648;
const INT32_MAX = 2147483647;
const DEFAULT_TOL = 0.001;

// ---- Errors -------------------------------------------------------------------

class VectorError extends Error {
  constructor(file, pointer, reason) {
    super(`${file}${pointer ? "#" + pointer : ""}: ${reason}`);
    this.file = file;
    this.pointer = pointer;
    this.reason = reason;
  }
}

const rel = (p) => relative(ROOT, p) || ".";
const abs = (p) => (isAbsolute(p) ? p : resolve(ROOT, p));
const ptr = (parts) => parts.map((p) => "/" + String(p).replace(/~/g, "~0").replace(/\//g, "~1")).join("");

// ---- Schema validation --------------------------------------------------------

function makeAjv() {
  // Same options as `ajv-cli --spec=draft2020 --strict=true` in shared/vectors/README.md.
  return new Ajv2020({ strict: true, allErrors: true });
}

function loadJson(path, fileLabel) {
  let text;
  try {
    text = readFileSync(path, "utf8");
  } catch (e) {
    throw new VectorError(fileLabel, "", `cannot read: ${e.message}`);
  }
  try {
    return JSON.parse(text);
  } catch (e) {
    throw new VectorError(fileLabel, "", `not valid JSON: ${e.message}`);
  }
}

// The most specific ajv errors first (deepest instance path), at most `max`.
function formatAjvErrors(errors, prefix, max = 8) {
  const seen = new Set();
  const out = [];
  // A failed subschema makes unevaluatedProperties report every key it would
  // have evaluated; those follow from the real error, so drop them when there is one.
  const isUnevaluated = (e) => e.keyword === "unevaluatedProperties";
  const isApplicator = (e) => ["if", "oneOf", "anyOf", "allOf"].includes(e.keyword);
  if (errors.some((e) => !isUnevaluated(e) && !isApplicator(e))) errors = errors.filter((e) => !isUnevaluated(e));
  const sorted = [...errors].sort((a, b) => b.instancePath.length - a.instancePath.length);
  for (const e of sorted) {
    if (isApplicator(e) && sorted.length > 1) continue;
    let msg = e.message;
    if (e.keyword === "not") msg = "value not allowed here (for example a new-Core-only value in a vector that targets garmin)";
    if (e.keyword === "additionalProperties" || e.keyword === "unevaluatedProperties") {
      msg = `unknown key "${e.params.additionalProperty ?? e.params.unevaluatedProperty}"`;
    } else if (e.keyword === "enum") {
      msg = `${e.message}: ${e.params.allowedValues.map((v) => JSON.stringify(v)).join(", ")}`;
    } else if (e.keyword === "false schema") {
      msg = "key not allowed here";
    }
    const key = prefix + e.instancePath + " " + msg;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push([prefix + e.instancePath, `${msg} (schema ${e.schemaPath})`]);
    if (out.length >= max) break;
  }
  if (out.length === 0 && errors.length > 0) {
    out.push([prefix + errors[0].instancePath, `${errors[0].message} (schema ${errors[0].schemaPath})`]);
  }
  return out;
}

class VectorSchema {
  constructor(schemaPath) {
    const schema = loadJson(schemaPath, rel(schemaPath));
    this.ajv = makeAjv();
    try {
      this.ajv.addSchema(schema);
      this.file = this.ajv.getSchema(schema.$id);
      this.vector = this.ajv.getSchema(schema.$id + "#/$defs/vector");
    } catch (e) {
      throw new VectorError(rel(schemaPath), "", `schema does not compile: ${e.message}`);
    }
  }
  // Errors as [pointer, reason]; per vector for an array file, so the pointer
  // names the vector.
  validate(data) {
    if (this.file(data)) return [];
    const items = Array.isArray(data) ? data.map((v, i) => [v, "/" + i]) : [[data, ""]];
    const out = [];
    if (Array.isArray(data) && data.length === 0) out.push(["", "a vector file needs at least one vector"]);
    for (const [v, prefix] of items) {
      if (!this.vector(v)) out.push(...formatAjvErrors(this.vector.errors, prefix));
    }
    if (out.length === 0) out.push(...formatAjvErrors(this.file.errors, ""));
    return out;
  }
}

// ---- Rules JSON Schema cannot express -------------------------------------------

function checkMonotonic(steps, base, file, errors) {
  let last = -1;
  steps.forEach((s, i) => {
    if (s.t < last) errors.push(new VectorError(file, ptr([...base, i, "t"]), `t goes backwards (${s.t} after ${last})`));
    last = Math.max(last, s.t);
  });
}

// Loads, validates and checks one vector file. Returns { vectors, errors }.
// `ids` maps id -> "file#pointer" across files (Requirement: ids unique).
export function checkVectorFile(name, data, schema, ids, sharedDir) {
  const file = name;
  const errors = [];
  const base = name.split("/").pop();
  if (!FILE_NAME_RE.test(base)) {
    errors.push(new VectorError(file, "", "file name must be lower-case kebab-case, e.g. end-paths.json"));
  }
  for (const [p, reason] of schema.validate(data)) errors.push(new VectorError(file, p, reason));
  if (errors.length) return { vectors: [], errors };
  const list = Array.isArray(data) ? data : [data];
  list.forEach((v, i) => {
    const vp = Array.isArray(data) ? [i] : [];
    const where = `${file}#${ptr([...vp, "id"])}`;
    if (ids.has(v.id)) errors.push(new VectorError(file, ptr([...vp, "id"]), `duplicate id "${v.id}" (first at ${ids.get(v.id)})`));
    else ids.set(v.id, where);
    if (v.kind === "match") checkMonotonic(v.steps, [...vp, "steps"], file, errors);
    if (v.kind === "present" || v.kind === "liveStatus") {
      v.cases.forEach((c, ci) => checkMonotonic(c.steps ?? [], [...vp, "cases", ci, "steps"], file, errors));
    }
    if (v.kind === "heatMap" && sharedDir) {
      v.cases.forEach((c, ci) => {
        if (!existsSync(join(sharedDir, c.record))) {
          errors.push(new VectorError(file, ptr([...vp, "cases", ci, "record"]), `record shared/${c.record} does not exist`));
        }
      });
    }
  });
  return { vectors: list.map((v, i) => ({ v, vp: Array.isArray(data) ? [i] : [] })), errors };
}

// ---- Monkey C literals -----------------------------------------------------------

function mcStr(s) {
  return '"' + s.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n").replace(/\r/g, "\\r").replace(/\t/g, "\\t") + '"';
}
function mcFloat(n) {
  if (Number.isInteger(n)) return `${n}.0`;
  let s = String(n);
  if (/e/i.test(s)) s = n.toFixed(20).replace(/0+$/, "");
  if (!s.includes(".")) s += ".0";
  return s;
}
const isInt32 = (n) => Number.isInteger(n) && n >= INT32_MIN && n <= INT32_MAX;
function mcNum(n, g, p, what) {
  if (!isInt32(n)) g.fail(p, `${what} ${n} does not fit a Monkey C Number (32-bit)`);
  return String(n);
}
const mcNumOrNull = (n, g, p, what) => (n === null ? "null" : mcNum(n, g, p, what));
const mcBool = (b) => (b ? "true" : "false");
const mcBoolOrNull = (b) => (b === null ? "null" : mcBool(b));
const mcFloatOrNull = (n) => (n === null ? "null" : mcFloat(n));
// A raw stored value (KeyValueStore.Stored rule): integers are Numbers (Longs
// beyond 32 bits), other numbers and {"float": x} are Floats.
function mcStored(v) {
  if (v === null) return "null";
  if (typeof v === "boolean") return mcBool(v);
  if (typeof v === "string") return mcStr(v);
  if (typeof v === "number") return Number.isInteger(v) ? (isInt32(v) ? String(v) : `${v}l`) : mcFloat(v);
  return mcFloat(v.float);
}
const describe = (v) => (v !== null && typeof v === "object" ? JSON.stringify(v) : JSON.stringify(v));

// Kebab-case to PascalCase: end-paths -> EndPaths, ko-et-01 -> KoEt01.
export const pascal = (s) => s.split("-").map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join("");

// ---- Garmin mapping ---------------------------------------------------------------

// do -> Garmin MatchController call; `returns` marks the calls that return a Boolean.
const DO_CALLS = {
  button: { call: () => "ctl.onButton()" },
  resumeTap: { call: () => "ctl.onResumeTapped()" },
  stopTap: { call: () => "ctl.onStopTapped()" },
  endHalfConfirmed: { call: () => "ctl.onEndHalfConfirmed()" },
  endMatchConfirmed: { call: () => "ctl.onEndMatchConfirmed()" },
  fullTimeEndMatch: { call: () => "ctl.onFullTimeEndMatch()" },
  extraTime: { call: () => "ctl.onExtraTimeChosen()" },
  penalties: { call: () => "ctl.onPenaltiesChosen()" },
  kick: { call: (s) => `ctl.onKick(${mcBool(s.home)}, ${mcBool(s.scored)})` },
  undoKick: { call: () => "ctl.onUndoKick()", returns: true },
  endShootoutConfirmed: { call: () => "ctl.onEndShootoutConfirmed()" },
  summaryDone: { call: () => "ctl.onSummaryDone()" },
  save: { call: () => "ctl.onSaveChosen()", returns: true },
  discardConfirmed: { call: () => "ctl.onDiscardConfirmed()", returns: true },
  resume: { call: () => "ctl.onResumeChosen()" },
  goal: { call: (s) => `ctl.onGoal(${mcBool(s.home)})` },
  undoGoal: { call: () => "ctl.onUndoGoal()", returns: true },
  lock: { call: (s) => `ctl.setLocked(${mcBool(s.on)})` },
  setting: { call: null, returns: true },
  tick: { call: () => "ctl.tick()" },
  appExit: { call: () => "ctl.onAppExit()" },
};
// setting key -> MatchController apply method; bool: the method takes a Boolean.
const APPLY = {
  halfLen: { fn: "applyHalfLength" },
  etLen: { fn: "applyEtLength" },
  numPeriods: { fn: "applyNumPeriods" },
  position: { fn: "applyPosition" },
  knockout: { fn: "applyKnockout", bool: true },
  scoreOn: { fn: "applyScoreEnabled", bool: true },
  clockDown: { fn: "applyClockDown", bool: true },
};
// settingsSet key -> SettingsModel setter.
const SETTERS = {
  halfLen: { fn: "setHalfLength" },
  etLen: { fn: "setEtLength" },
  numPeriods: { fn: "setNumPeriods", min: true },
  position: { fn: "setPosition" },
  knockout: { fn: "setKnockout", bool: true },
  scoreOn: { fn: "setScoreEnabled", bool: true },
  clockDown: { fn: "setClockDown", bool: true },
};
// settings value key -> SettingsModel getter.
const GETTERS = {
  halfLen: "halfLength()",
  numPeriods: "numPeriods()",
  position: "position()",
  scoreOn: "scoreEnabled()",
  remindOff: "reminderDismissed()",
  clockDown: "clockDown()",
  etLen: "etLength()",
  knockout: "knockout()",
};
// Integer read-model values: expect key -> MatchController call.
const INT_READS = {
  period: "ctl.getPeriod()",
  clockMs: "ctl.clockMs()",
  stoppageMs: "ctl.stoppageMs()",
  periodPlayingMs: "ctl.periodPlayingMs()",
  totalPlayingMs: "ctl.totalPlayingMs()",
  periodSidelineMs: "ctl.periodSidelineMs()",
  totalSidelineMs: "ctl.totalSidelineMs()",
  halftimeMs: "ctl.halftimeMs()",
  summaryElapsedMs: "ctl.summaryElapsedMs()",
  alertCount: "ctl.alertCount()",
  decidedCount: "ctl.decidedCount()",
  home: "ctl.homeScore()",
  away: "ctl.awayScore()",
};
const BOOL_READS = {
  locked: "ctl.isLocked()",
  endHalfDue: "ctl.endHalfDue()",
  isLastPeriod: "ctl.isLastPeriod()",
  offersExtraTime: "ctl.offersExtraTime()",
};
const ALERTS = {
  endOfHalf: "alr.endOfHalfCount",
  goalTick: "alr.goalTickCount",
  shootoutDecided: "alr.shootoutDecidedCount",
  sidelineOn: "alr.sidelineOnCount",
  sidelineOff: "alr.sidelineOffCount",
};
const FACTS = ["halfLen", "numPeriods", "position", "home", "away", "etLen", "penHome", "penAway"];
const PS_INT = ["period", "durationMs", "stoppageMs", "playingMs", "sidelineMs", "avgHr", "maxHr"];
const PS_FLOAT = ["distanceM", "maxSpeedMps"];
const METRIC_FIELDS = {
  nullInfo: (v) => mcBool(v),
  distanceM: mcFloatOrNull,
  hr: null,
  avgHr: null,
  maxHr: null,
  speedMps: mcFloatOrNull,
  maxSpeedMps: mcFloatOrNull,
  calories: null,
  gpsQuality: null,
  hrSensorOk: mcBoolOrNull,
};
const SWIPE = { up: "InputPolicy.SWIPE_UP", right: "InputPolicy.SWIPE_RIGHT", down: "InputPolicy.SWIPE_DOWN", left: "InputPolicy.SWIPE_LEFT" };
const UNITS = { metric: "System.UNIT_METRIC", statute: "System.UNIT_STATUTE" };

// ---- Code emitter -----------------------------------------------------------------

const I1 = "    ";
const I2 = I1 + I1;
const I3 = I2 + I1;
const I4 = I3 + I1;

class FileGen {
  constructor(file) {
    this.file = file;
    this.errors = [];
    this.helpers = new Set();
    this.names = new Map();
    this.needsSystem = false;
    this.out = [];
  }
  fail(pointer, reason) {
    this.errors.push(new VectorError(this.file, pointer, `Garmin core cannot express this: ${reason}`));
  }
  name(n, pointer) {
    if (this.names.has(n)) this.errors.push(new VectorError(this.file, pointer, `Monkey C name ${n} clashes with the vector at ${this.names.get(n)}`));
    else this.names.set(n, pointer);
    return n;
  }
  use(h) {
    this.helpers.add(h);
    return h;
  }
}

// chkEq call line: `ok = chkEq(logger, w, what, want, got) && ok;`
const eqLine = (g, ind, what, want, got) => `${ind}ok = ${g.use("chkEq")}(logger, w, ${mcStr(what)}, ${want}, ${got}) && ok;`;
const nearLine = (g, ind, what, want, got, tol) =>
  `${ind}ok = ${g.use("chkNear")}(logger, w, ${mcStr(what)}, ${want}, ${got}, ${mcFloat(tol)}) && ok;`;

// Checks for one match expect / final object. ctx.returnsVar is set when the
// step's call returns a Boolean held in `r`.
function emitExpect(g, exp, p, ctx, ind) {
  const lines = [];
  for (const [k, v] of Object.entries(exp)) {
    const kp = p + "/" + k;
    if (k === "state") lines.push(eqLine(g, ind, `state (${v})`, `MatchState.${v}`, "ctl.getState()"));
    else if (k === "endReason") lines.push(eqLine(g, ind, `endReason (${v})`, v === null ? "null" : `MatchState.${v}`, "ctl.endReason()"));
    else if (k === "breakKind") lines.push(eqLine(g, ind, `breakKind (${v})`, `Periods.${v}`, "ctl.breakKind()"));
    else if (k in INT_READS) lines.push(eqLine(g, ind, k, mcNumOrNull(v, g, kp, k), INT_READS[k]));
    else if (k in BOOL_READS) lines.push(eqLine(g, ind, k, mcBool(v), BOOL_READS[k]));
    else if (k === "gps") lines.push(eqLine(g, ind, `gps (${v})`, mcBool(v === "on"), "gps.enabled"));
    else if (k === "returns") {
      if (!ctx.returns) {
        g.fail(kp, ctx.doName ? `do "${ctx.doName}" returns nothing on Garmin` : "returns needs a do");
      } else lines.push(eqLine(g, ind, "returns", mcBool(v), "r"));
    } else if (k === "alerts") {
      for (const [a, n] of Object.entries(v)) lines.push(eqLine(g, ind, `alerts.${a}`, mcNum(n, g, kp + "/" + a, a), ALERTS[a]));
    } else if (k === "recorder") {
      lines.push(eqLine(g, ind, "recorder", mcStr(v.join(",")), `${g.use("life")}(rec)`));
    } else if (k === "facts") {
      for (const f of FACTS) if (f in v) lines.push(eqLine(g, ind, `facts.${f}`, mcNumOrNull(v[f], g, kp + "/" + f, f), `rec.${f}`));
    } else if (k === "pens") {
      if (v === null) lines.push(eqLine(g, ind, "pens", "null", "ctl.shootout()"));
      else {
        const opt = (x) => (x === undefined ? "null" : mcNum(x, g, kp, "pens"));
        lines.push(
          `${ind}ok = ${g.use("chkPens")}(logger, w, ctl.shootout(), ${mcNum(v.home, g, kp, "pens")}, ${mcNum(v.away, g, kp, "pens")}, ${opt(v.homeKicks)}, ${opt(v.awayKicks)}) && ok;`
        );
      }
    } else if (k === "periodStats") {
      ctx.usesPs = true;
      lines.push(`${ind}ps = ctl.periodStats();`);
      lines.push(`${ind}if (!${g.use("chkEq")}(logger, w, "periodStats.size", ${v.length}, ps.size())) {`);
      lines.push(`${ind}${I1}return false;`);
      lines.push(`${ind}}`);
      v.forEach((item, i) => {
        for (const f of PS_INT) {
          if (f in item) lines.push(eqLine(g, ind, `periodStats[${i}].${f}`, mcNumOrNull(item[f], g, `${kp}/${i}/${f}`, f), `ps[${i}].${f}`));
        }
        for (const f of PS_FLOAT) {
          if (f in item) lines.push(nearLine(g, ind, `periodStats[${i}].${f}`, mcFloatOrNull(item[f]), `ps[${i}].${f}`, DEFAULT_TOL));
        }
      });
    } else g.fail(kp, `unknown expect key ${k}`);
  }
  return lines;
}

function emitStep(g, s, i, p, vid, ind) {
  const lines = [];
  const what = [s.do ?? (s.metrics ? "metrics" : "expect")];
  if (s.do === "goal") what.push(s.home ? "home" : "away");
  if (s.do === "kick") what.push(s.home ? "home" : "away", s.scored ? "scored" : "missed");
  if (s.do === "lock") what.push(s.on ? "on" : "off");
  if (s.do === "setting") what.push(s.key, describe(s.value));
  lines.push(`${ind}// step ${i}: t ${s.t}, ${what.join(" ")}${s.note ? " (" + s.note.replace(/\s+/g, " ") + ")" : ""}`);
  lines.push(`${ind}time.now = ${mcNum(s.t, g, p + "/t", "t")};`);
  if (s.metrics) {
    for (const [k, v] of Object.entries(s.metrics)) {
      const f = METRIC_FIELDS[k];
      lines.push(`${ind}met.${k} = ${f ? f(v) : mcNumOrNull(v, g, `${p}/metrics/${k}`, k)};`);
    }
  }
  const ctx = { returns: false, doName: s.do, usesR: false };
  if (s.do) {
    const d = DO_CALLS[s.do];
    let call;
    if (!d) g.fail(p + "/do", `do "${s.do}" exists only in the new Cores`);
    else if (s.do === "setting") {
      const a = APPLY[s.key];
      if (a.bool && typeof s.value !== "boolean") g.fail(p + "/value", `${a.fn} takes a Boolean, got ${describe(s.value)}`);
      call = `ctl.${a.fn}(${a.bool ? mcBool(s.value) : mcStored(s.value)})`;
    } else call = d.call(s);
    if (d && call) {
      const wantsR = d.returns && s.expect && "returns" in s.expect;
      if (wantsR) {
        lines.push(`${ind}r = ${call};`);
        ctx.returns = true;
      } else lines.push(`${ind}${call};`);
    }
  }
  if (s.expect) {
    lines.push(`${ind}if (check) {`);
    lines.push(`${ind}${I1}w = ${mcStr(`${vid} step ${i}`)};`);
    lines.push(...emitExpect(g, s.expect, p + "/expect", ctx, ind + I1));
    lines.push(`${ind}${I1}if (!ok) {`);
    lines.push(`${ind}${I2}return false;`);
    lines.push(`${ind}${I1}}`);
    lines.push(`${ind}}`);
  }
  return { lines, usesR: ctx.returns, usesPs: !!ctx.usesPs };
}

function chunks(arr, n) {
  const out = [];
  for (let i = 0; i < arr.length; i += n) out.push(arr.slice(i, i + n));
  return out.length ? out : [[]];
}

function emitMatch(g, v, vp) {
  const P = pascal(v.id);
  const base = ptr(vp);
  const parts = chunks(v.steps.map((s, i) => [s, i]), STEP_CHUNK);
  const runName = (k) => g.name(`run${P}S${k + 1}`, base);
  const runs = parts.map((_, k) => runName(k));
  const out = g.out;
  out.push(`${I1}// ${v.id}: ${v.title.replace(/\s+/g, " ")}`);
  parts.forEach((_, k) => {
    const fn = g.name(parts.length === 1 ? `vec${P}` : `vec${P}Part${k + 1}`, base);
    out.push(`${I1}(:test)`);
    out.push(`${I1}function ${fn}(logger as Test.Logger) as Boolean {`);
    out.push(`${I2}var time = new FakeTime(0);`);
    out.push(`${I2}var rec = new FakeRecorder(time);`);
    out.push(`${I2}var met = new FakeMetrics(rec);`);
    out.push(`${I2}var gps = new FakeGps();`);
    out.push(`${I2}var alr = new FakeAlerts();`);
    out.push(`${I2}var store = new MemoryStore();`);
    for (const [key, val] of Object.entries(v.store ?? {})) {
      if (val !== null) out.push(`${I2}store.data.put(${mcStr(key)}, ${mcStored(val)});`);
    }
    out.push(`${I2}var settings = new SettingsModel(store);`);
    out.push(`${I2}settings.load();`);
    out.push(`${I2}var ctl = new MatchController(rec, met, gps, alr, time, settings);`);
    const calls = [];
    for (let j = 0; j <= k; j++) calls.push(`${runs[j]}(logger, time, rec, met, gps, alr, ctl, ${j === k ? "true" : "false"})`);
    out.push(`${I2}return ${calls.join(`\n${I3}&& `)};`);
    out.push(`${I1}}`);
  });
  parts.forEach((part, k) => {
    const body = [];
    let usesR = false;
    let usesPs = false;
    for (const [s, i] of part) {
      const r = emitStep(g, s, i, `${base}/steps/${i}`, v.id, I2);
      body.push(...r.lines);
      usesR ||= r.usesR;
      usesPs ||= r.usesPs;
    }
    if (k === parts.length - 1 && v.final) {
      const ctx = { returns: false, doName: null };
      body.push(`${I2}// final`);
      body.push(`${I2}if (check) {`);
      body.push(`${I3}w = ${mcStr(`${v.id} final`)};`);
      body.push(...emitExpect(g, v.final, `${base}/final`, ctx, I3));
      body.push(`${I2}}`);
      usesPs ||= !!ctx.usesPs;
    }
    const first = part[0][1];
    const last = part[part.length - 1][1];
    out.push(`${I1}// ${v.id} steps ${first} to ${last}${k === parts.length - 1 && v.final ? " and final" : ""}; checks only when check is true.`);
    out.push(`${I1}function ${runs[k]}(logger as Test.Logger, time as FakeTime, rec as FakeRecorder,`);
    out.push(`${I3}met as FakeMetrics, gps as FakeGps, alr as FakeAlerts, ctl as MatchController,`);
    out.push(`${I3}check as Boolean) as Boolean {`);
    out.push(`${I2}var ok = true;`);
    out.push(`${I2}var w = "";`);
    if (usesR) out.push(`${I2}var r = false;`);
    if (usesPs) out.push(`${I2}var ps = [] as Array<PeriodStats>;`);
    out.push(...body);
    out.push(`${I2}return ok;`);
    out.push(`${I1}}`);
  });
}

// One table case: lines of checks (w already set). Returns the lines.
function emitCase(g, kind, c, p, vars) {
  const L = [];
  const ind = I2;
  const e = c.expect;
  const n = (x, what) => mcNum(x, g, p + "/" + what, what);
  switch (kind) {
    case "tap":
      L.push(eqLine(g, ind, `onTap (${e})`, `InputPolicy.${e}`,
        `InputPolicy.onTap(MatchState.${c.state}, ${mcBool(c.locked)}, ${n(c.page, "page")}, ${n(c.x, "x")}, ${n(c.y, "y")}, ${n(c.w, "w")}, ${n(c.h, "h")}, ${mcBool(c.scoreOn)})`));
      break;
    case "swipe":
      L.push(eqLine(g, ind, "onSwipe", n(e, "expect"), `InputPolicy.onSwipe(${mcBool(c.locked)}, ${SWIPE[c.dir]}, ${n(c.page, "page")}, ${n(c.pageCount, "pageCount")})`));
      break;
    case "back":
      L.push(eqLine(g, ind, "onBack", mcBool(e), `InputPolicy.onBack(${mcBool(c.locked)}, MatchState.${c.state})`));
      break;
    case "consumesUnmapped":
      L.push(eqLine(g, ind, "consumesUnmapped", mcBool(e), `InputPolicy.consumesUnmapped(MatchState.${c.state})`));
      break;
    case "periods": {
      const pn = `${n(c.p, "p")}, ${n(c.n, "n")}`;
      for (const [k, v] of Object.entries(e)) {
        if (k === "kind") L.push(eqLine(g, ind, `kind (${v})`, `Periods.${v}`, `Periods.kind(${pn})`));
        else if (k === "label") L.push(eqLine(g, ind, "label", mcStr(v), `Periods.label(${pn})`));
        else if (k === "isEt" || k === "isLastRegulation" || k === "isLastEt") L.push(eqLine(g, ind, k, mcBool(v), `Periods.${k}(${pn})`));
        else if (k === "lengthMin") L.push(eqLine(g, ind, k, n(v, "expect/lengthMin"), `Periods.lengthMin(${pn}, ${n(c.halfMin, "halfMin")}, ${n(c.etMin, "etMin")})`));
        else if (k === "breakKind") L.push(eqLine(g, ind, `breakKind (${v})`, `Periods.${v}`, `Periods.breakKind(${pn})`));
        else if (k === "endKind") L.push(eqLine(g, ind, `endKind (${v})`, `Periods.${v}`, `Periods.endKind(${pn})`));
      }
      break;
    }
    case "format": {
      const a = c.args;
      if (c.fn === "mmss") L.push(eqLine(g, ind, "mmss", mcStr(e), `Format.mmss(${mcNumOrNull(a[0], g, p + "/args/0", "ms")})`));
      else if (c.fn === "plusMmss") L.push(eqLine(g, ind, "plusMmss", mcStr(e), `Format.plusMmss(${n(a[0], "args/0")})`));
      else if (c.fn === "displayClockMs" || c.fn === "isCountingDown") {
        if (c.fn === "displayClockMs" ? !Number.isInteger(e) : typeof e !== "boolean") {
          g.fail(p + "/expect", `${c.fn} returns a ${c.fn === "displayClockMs" ? "Number" : "Boolean"}, expect is ${describe(e)}`);
          break;
        }
        L.push(eqLine(g, ind, c.fn, c.fn === "displayClockMs" ? n(e, "expect") : mcBool(e),
          `Format.${c.fn}(${n(a[0], "args/0")}, ${n(a[1], "args/1")}, ${mcBool(a[2])})`));
      } else if (c.fn === "metric") {
        const val = a[0] === null ? "null" : Number.isInteger(a[0]) ? (isInt32(a[0]) ? String(a[0]) : `${a[0]}l`) : mcFloat(a[0]);
        L.push(eqLine(g, ind, "metric", mcStr(e), `Format.metric(${val}, ${n(a[1], "args/1")})`));
      }
      break;
    }
    case "scoreLine":
      L.push(eqLine(g, ind, "scoreLine", e === null ? "null" : mcStr(e),
        `Format.scoreLine(${mcNumOrNull(c.home, g, p, "home")}, ${mcNumOrNull(c.away, g, p, "away")}, ${mcNumOrNull(c.penHome, g, p, "penHome")}, ${mcNumOrNull(c.penAway, g, p, "penAway")})`));
      break;
    case "units":
      g.needsSystem = true;
      L.push(nearLine(g, ind, c.fn, mcFloatOrNull(e), `Units.${c.fn}(${mcFloatOrNull(c.value)}, ${UNITS[c.units]})`, c.tol ?? DEFAULT_TOL));
      break;
    case "hrZones": {
      if (c.maxHr !== undefined || e.zones !== undefined) {
        g.fail(p + "/maxHr", "Garmin has no Max HR setting (fromMaxHr)");
        break;
      }
      const zones = c.zones === null ? "null" : `[${c.zones.map((z, i) => mcNum(z, g, `${p}/zones/${i}`, "zone bound")).join(", ")}] as Array<Number>`;
      L.push(eqLine(g, ind, "zoneFor", mcNumOrNull(e.zone, g, p + "/expect/zone", "zone"), `HrZones.zoneFor(${mcNumOrNull(c.hr, g, p + "/hr", "hr")}, ${zones})`));
      break;
    }
    case "settingsLoad":
    case "settingsSet": {
      vars.add("settings");
      L.push(`${ind}store = new MemoryStore();`);
      for (const [key, val] of Object.entries(c.store ?? {})) {
        if (val !== null) L.push(`${ind}store.data.put(${mcStr(key)}, ${mcStored(val)});`);
      }
      if (kind === "settingsLoad") L.push(`${ind}before = ${g.use("snap")}(store);`);
      L.push(`${ind}s = new SettingsModel(store);`);
      L.push(`${ind}s.load();`);
      let values = e;
      let writes = c.writes;
      if (kind === "settingsSet") {
        L.push(`${ind}count0 = store.writeCount;`);
        L.push(`${ind}before = ${g.use("snap")}(store);`);
        const st = SETTERS[c.key];
        if (!st) {
          g.fail(p + "/key", `no Garmin setting ${c.key}`);
          break;
        }
        if (st.bool && typeof c.value !== "boolean") {
          g.fail(p + "/value", `${st.fn} takes a Boolean, got ${describe(c.value)}`);
          break;
        }
        const arg = st.bool ? mcBool(c.value) : mcStored(c.value);
        const call = st.min ? `s.${st.fn}(${arg}, ${n(c.minAllowed, "minAllowed")})` : `s.${st.fn}(${arg})`;
        L.push(eqLine(g, ind, `${st.fn} returns`, mcBool(e.returns), call));
        values = e.values;
        writes = e.writes;
      }
      for (const [k, v] of Object.entries(values ?? {})) {
        L.push(eqLine(g, ind, k, typeof v === "boolean" ? mcBool(v) : n(v, k), `s.${GETTERS[k]}`));
      }
      if (writes) {
        const entries = Object.entries(writes).map(([k, v]) => `${mcStr(k)} => ${v === null ? "null" : typeof v === "boolean" ? mcBool(v) : n(v, "writes/" + k)}`);
        L.push(`${ind}ok = ${g.use("chkWrites")}(logger, w, store, before, ${kind === "settingsSet" ? "count0" : "0"}, {${entries.length ? " " + entries.join(", ") + " " : ""}}) && ok;`);
        if (kind === "settingsSet") vars.add("count0");
      }
      break;
    }
    case "shootout": {
      vars.add("shootout");
      L.push(`${ind}sh = new Shootout();`);
      c.ops.forEach((op, i) => {
        const call = op.op === "add" ? `sh.add(${mcBool(op.home)}, ${mcBool(op.scored)})` : "sh.undo()";
        if (op.returns !== undefined) L.push(eqLine(g, ind, `ops[${i}] returns`, mcBool(op.returns), call));
        else L.push(`${ind}${call};`);
      });
      const reads = { home: "sh.score(true)", away: "sh.score(false)", homeKicks: "sh.kicks(true)", awayKicks: "sh.kicks(false)", size: "sh.size()" };
      for (const [k, v] of Object.entries(e)) {
        if (k in reads) L.push(eqLine(g, ind, k, n(v, "expect/" + k), reads[k]));
        else if (k === "decided") L.push(eqLine(g, ind, k, mcBool(v), "sh.isDecided()"));
        else if (k === "winner") L.push(eqLine(g, ind, `winner (${v})`, `Shootout.${v}`, "sh.winner()"));
      }
      break;
    }
    default:
      g.fail(p, `kind ${kind} has no Garmin mapping`);
  }
  return L;
}

function emitTable(g, v, vp) {
  const P = pascal(v.id);
  const base = ptr(vp);
  const parts = chunks(v.cases.map((c, i) => [c, i]), CASE_CHUNK);
  const out = g.out;
  out.push(`${I1}// ${v.id}: ${v.title.replace(/\s+/g, " ")}`);
  parts.forEach((part, k) => {
    const fn = g.name(parts.length === 1 ? `vec${P}` : `vec${P}Part${k + 1}`, base);
    const vars = new Set();
    const body = [];
    for (const [c, i] of part) {
      body.push(`${I2}// case ${i}${c.note ? ": " + c.note.replace(/\s+/g, " ") : ""}`);
      body.push(`${I2}w = ${mcStr(`${v.id} case ${i}`)};`);
      body.push(...emitCase(g, v.kind, c, `${base}/cases/${i}`, vars));
    }
    out.push(`${I1}(:test)`);
    out.push(`${I1}function ${fn}(logger as Test.Logger) as Boolean {`);
    out.push(`${I2}var ok = true;`);
    out.push(`${I2}var w = "";`);
    if (vars.has("settings")) {
      out.push(`${I2}var store = new MemoryStore();`);
      out.push(`${I2}var s = new SettingsModel(store);`);
      out.push(`${I2}var before = {} as Dictionary;`);
      if (vars.has("count0")) out.push(`${I2}var count0 = 0;`);
    }
    if (vars.has("shootout")) out.push(`${I2}var sh = new Shootout();`);
    out.push(...body);
    out.push(`${I2}return ok;`);
    out.push(`${I1}}`);
  });
}

// Shared helpers, emitted only when used, in this order.
const HELPERS = {
  chkEq: `    // Logs "<where> <what>: expected <want>, got <got>" and returns false unless
    // want equals got (null equals only null).
    function chkEq(logger as Test.Logger, where as String, what as String, want as Object?,
            got as Object?) as Boolean {
        if (want == null ? got == null : (want as Object).equals(got)) {
            return true;
        }
        logger.error(where + " " + what + ": expected " + want + ", got " + got);
        return false;
    }`,
  chkNear: `    // As chkEq for Floats: equal within the absolute tolerance tol.
    function chkNear(logger as Test.Logger, where as String, what as String, want as Float?,
            got as Float?, tol as Float) as Boolean {
        if (want == null || got == null) {
            return chkEq(logger, where, what, want, got);
        }
        var d = (want as Float) - (got as Float);
        if (d <= tol && d >= -tol) {
            return true;
        }
        logger.error(where + " " + what + ": expected " + want + ", got " + got + " (tolerance " + tol + ")");
        return false;
    }`,
  chkPens: `    // Shootout Score (and Kicks when given) of the Match's Shootout.
    function chkPens(logger as Test.Logger, where as String, sh as Shootout?, home as Number,
            away as Number, homeKicks as Number?, awayKicks as Number?) as Boolean {
        if (sh == null) {
            logger.error(where + " pens: expected a Shootout, got none");
            return false;
        }
        var s = sh as Shootout;
        var ok = chkEq(logger, where, "pens.home", home, s.score(true));
        ok = chkEq(logger, where, "pens.away", away, s.score(false)) && ok;
        if (homeKicks != null) {
            ok = chkEq(logger, where, "pens.homeKicks", homeKicks, s.kicks(true)) && ok;
        }
        if (awayKicks != null) {
            ok = chkEq(logger, where, "pens.awayKicks", awayKicks, s.kicks(false)) && ok;
        }
        return ok;
    }`,
  life: `    // The recorder lifecycle calls (create, start, stop, addLap, save, discard)
    // in order, comma-separated.
    function life(rec as FakeRecorder) as String {
        var out = "";
        for (var i = 0; i < rec.calls.size(); i++) {
            var c = rec.calls[i];
            if (c.equals("create") || c.equals("start") || c.equals("stop") || c.equals("addLap")
                    || c.equals("save") || c.equals("discard")) {
                out = out.length() == 0 ? c : out + "," + c;
            }
        }
        return out;
    }`,
  snap: `    // A copy of the store contents.
    function snap(store as MemoryStore) as Dictionary {
        var out = {} as Dictionary;
        var keys = store.data.keys();
        for (var i = 0; i < keys.size(); i++) {
            out.put(keys[i], store.data.get(keys[i]));
        }
        return out;
    }`,
  chkWrites: `    // Exactly want.size() store writes since count0; every key in want holds its
    // value and every other key is as in before.
    function chkWrites(logger as Test.Logger, where as String, store as MemoryStore,
            before as Dictionary, count0 as Number, want as Dictionary) as Boolean {
        var ok = chkEq(logger, where, "writes", want.size(), store.writeCount - count0);
        var keys = store.data.keys();
        for (var i = 0; i < keys.size(); i++) {
            var k = keys[i];
            ok = chkEq(logger, where, "store " + k, want.hasKey(k) ? want.get(k) : before.get(k),
                store.data.get(k)) && ok;
        }
        var wk = want.keys();
        for (var j = 0; j < wk.size(); j++) {
            if (!store.data.hasKey(wk[j] as String)) {
                logger.error(where + " store " + wk[j] + ": expected a write, got none");
                ok = false;
            }
        }
        return ok;
    }`,
};
// chkNear and chkPens call chkEq.
const HELPER_DEPS = { chkNear: ["chkEq"], chkPens: ["chkEq"], chkWrites: ["chkEq"] };

// Monkey C source for one vector file, or null when no vector targets garmin.
// Throws nothing; errors are collected in the returned object.
export function generateFile(fileLabel, baseName, entries) {
  const g = new FileGen(fileLabel);
  const mine = entries.filter(({ v }) => v.targets.includes("garmin") && !NEW_CORE_KINDS.has(v.kind));
  if (mine.length === 0) return { source: null, errors: [], count: 0 };
  for (const { v, vp } of mine) {
    if (g.out.length) g.out.push("");
    if (v.kind === "match") emitMatch(g, v, vp);
    else emitTable(g, v, vp);
  }
  for (const h of [...g.helpers]) for (const d of HELPER_DEPS[h] ?? []) g.helpers.add(d);
  const mod = `Vec${pascal(baseName.replace(/\.json$/, ""))}`;
  const head = [
    "import Toybox.Lang;",
    ...(g.needsSystem ? ["import Toybox.System;"] : []),
    "import Toybox.Test;",
    `// Generated by tools/vectorgen/gen.mjs from ${fileLabel}.`,
    "// Do not edit: change the vector and run scripts/vectors.sh gen. Git-ignored.",
    "(:test)",
    `module ${mod} {`,
  ];
  const helpers = Object.keys(HELPERS).filter((h) => g.helpers.has(h)).map((h) => HELPERS[h]);
  const body = [...g.out, ...helpers.flatMap((h) => ["", h])];
  return { source: [...head, ...body, "}", ""].join("\n"), errors: g.errors, count: mine.length, module: mod };
}

// ---- Commands ---------------------------------------------------------------------

function listVectorFiles(dir) {
  if (!existsSync(dir)) throw new VectorError(rel(dir), "", "vector directory does not exist");
  return readdirSync(dir).filter((f) => f.endsWith(".json") && f !== SCHEMA_FILE_NAME).sort();
}

// Validates every vector file in dir; with outDir, deletes stale Vec*Test.mc
// there and writes the generated files. Returns { errors, lines }.
export function run({ vectorsDir, schemaPath, outDir, sharedDir }) {
  const errors = [];
  const lines = [];
  let schema;
  try {
    schema = new VectorSchema(schemaPath);
  } catch (e) {
    return { errors: [e], lines };
  }
  if (outDir) {
    if (!existsSync(outDir)) mkdirSync(outDir, { recursive: true });
    for (const f of readdirSync(outDir).filter((f) => STALE_RE.test(f))) unlinkSync(join(outDir, f));
  }
  let files;
  try {
    files = listVectorFiles(vectorsDir);
  } catch (e) {
    return { errors: [e], lines };
  }
  const ids = new Map();
  const outputs = [];
  let nVectors = 0;
  let nGarmin = 0;
  for (const f of files) {
    const label = rel(join(vectorsDir, f));
    let data;
    try {
      data = loadJson(join(vectorsDir, f), label);
    } catch (e) {
      errors.push(e);
      continue;
    }
    const { vectors, errors: errs } = checkVectorFile(label, data, schema, ids, sharedDir);
    errors.push(...errs);
    if (errs.length) continue;
    const gen = generateFile(label, f, vectors);
    errors.push(...gen.errors);
    nVectors += vectors.length;
    nGarmin += gen.count;
    const target = gen.source ? `Vec${pascal(f.replace(/\.json$/, ""))}Test.mc` : null;
    lines.push(`${label}: ${vectors.length} vector(s), ${gen.count} for garmin${target && outDir ? " -> " + rel(join(outDir, target)) : ""}`);
    if (gen.source && !gen.errors.length) outputs.push([target, gen.source]);
  }
  if (outDir && errors.length === 0) {
    for (const [name, src] of outputs) writeFileSync(join(outDir, name), src);
  }
  lines.push(
    `SUMMARY files=${files.length} vectors=${nVectors} garmin=${nGarmin} generated=${outDir && !errors.length ? outputs.length : 0} errors=${errors.length}`
  );
  return { errors, lines };
}

// True when the ajv error e comes from the rule node at schema path n: the
// error's schemaPath is inside n, or (ajv reports paths inside a $ref target
// relative to that target) the error's instancePath is the instance location
// n validates. That location is n's properties/items segments; a node under
// $defs can be reached from any parent, so it matches at any depth.
function ruleMatches(n, e) {
  if (e.schemaPath === n || e.schemaPath.startsWith(n + "/")) return true;
  const seg = n.replace(/^#\//, "").split("/");
  let anyDepth = false;
  if (seg[0] === "$defs") {
    anyDepth = true;
    seg.splice(0, 2);
  }
  const inst = [];
  for (let i = 0; i < seg.length; i++) {
    if (seg[i] === "properties") inst.push(seg[++i].replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
    else if (seg[i] === "items") inst.push("\\d+");
    else if (seg[i] === "prefixItems") inst.push(seg[++i]);
    else if (["allOf", "anyOf", "oneOf"].includes(seg[i])) i++;
  }
  // A whole $defs entry (e.g. #/$defs/distanceM) has no location of its own;
  // ajv reports its errors under its own path, matched above.
  if (anyDepth && inst.length === 0) return false;
  const re = new RegExp(`^${anyDepth ? "(/[^/]+)*" : ""}${inst.map((s) => "/" + s).join("")}(/.*)?$`);
  return re.test(e.instancePath);
}

// Match_Record fixtures: valid-*.json must pass the schema; invalid-*.json whose
// _expectRule is a schema rule ("$comment": "rule: <name>") must fail it at that
// rule's node; the cross-field rules are checked by the Cores (docs/match-record.md).
export function checkRecords({ recordsDir, recordSchemaPath }) {
  const errors = [];
  const lines = [];
  const label = rel(recordSchemaPath);
  const schema = loadJson(recordSchemaPath, label);
  const ruleNodes = new Map();
  (function walk(node, path) {
    if (node === null || typeof node !== "object") return;
    if (typeof node.$comment === "string") {
      const m = /^rule: ([a-z0-9-]+)$/.exec(node.$comment);
      if (m) ruleNodes.set(m[1], [...(ruleNodes.get(m[1]) ?? []), "#" + path]);
    }
    for (const [k, v] of Object.entries(node)) walk(v, path + "/" + k);
  })(schema, "");
  // strictTypes and strictTuples off: the record schema leaves "type" implicit
  // under some if/then nodes and narrows tuples in a then branch, which ajv's
  // strict lints reject but which change no validation result. Unknown keywords
  // (strictSchema) still fail.
  const ajv = new Ajv2020({
    strictSchema: true, strictNumbers: true, strictRequired: true, strictTypes: false, strictTuples: false,
    allErrors: true,
  });
  let validate;
  try {
    validate = ajv.compile(schema);
  } catch (e) {
    return { errors: [new VectorError(label, "", `schema does not compile: ${e.message}`)], lines };
  }
  const files = existsSync(recordsDir) ? readdirSync(recordsDir).filter((f) => f.endsWith(".json")).sort() : [];
  let nValid = 0;
  let nInvalid = 0;
  let nCross = 0;
  for (const f of files) {
    const fl = rel(join(recordsDir, f));
    let data;
    try {
      data = loadJson(join(recordsDir, f), fl);
    } catch (e) {
      errors.push(e);
      continue;
    }
    const ok = validate(data);
    if (f.startsWith("valid-")) {
      nValid++;
      if (!ok) for (const [p, r] of formatAjvErrors(validate.errors, "")) errors.push(new VectorError(fl, p, r));
    } else if (f.startsWith("invalid-")) {
      const rule = data && data._expectRule;
      if (typeof rule !== "string") {
        errors.push(new VectorError(fl, "/_expectRule", "missing _expectRule"));
        continue;
      }
      const nodes = ruleNodes.get(rule);
      if (!nodes) {
        nCross++;
        lines.push(`${fl}: cross-field rule ${rule}, checked by the Cores`);
        continue;
      }
      nInvalid++;
      if (ok) {
        errors.push(new VectorError(fl, "", `passes the schema, but its rule ${rule} is a schema rule and must fail`));
      } else if (!validate.errors.some((e) => nodes.some((n) => ruleMatches(n, e)))) {
        const got = formatAjvErrors(validate.errors, "", 3).map(([p, r]) => `${p} ${r}`).join("; ");
        errors.push(new VectorError(fl, "", `fails the schema, but not at rule ${rule} (${nodes.join(", ")}): ${got}`));
      }
    } else {
      errors.push(new VectorError(fl, "", "fixture name must start with valid- or invalid-"));
    }
  }
  lines.push(`SUMMARY records=${files.length} valid=${nValid} invalid-schema=${nInvalid} invalid-cross-field=${nCross} errors=${errors.length}`);
  return { errors, lines };
}

// ---- Self-test ----------------------------------------------------------------------

function selfTest(schemaPath) {
  const failures = [];
  const testDir = join(TOOL_DIR, "test");
  const expectedDir = join(testDir, "expected");
  const tmp = mkdtempSync(join(tmpdir(), "vectorgen-"));
  try {
    // 1. Stale Vec*Test.mc files go; other files stay.
    writeFileSync(join(tmp, "VecStaleTest.mc"), "// stale\n");
    writeFileSync(join(tmp, "Keep.mc"), "// keep\n");
    const res = run({ vectorsDir: join(testDir, "vectors"), schemaPath, outDir: tmp, sharedDir: join(ROOT, "shared") });
    for (const e of res.errors) failures.push(`fixture vectors: ${e.message}`);
    if (existsSync(join(tmp, "VecStaleTest.mc"))) failures.push("stale VecStaleTest.mc was not deleted");
    if (!existsSync(join(tmp, "Keep.mc"))) failures.push("Keep.mc was deleted");
    // 2. Generated files equal the expected files byte for byte.
    const got = readdirSync(tmp).filter((f) => STALE_RE.test(f)).sort();
    const want = readdirSync(expectedDir).filter((f) => STALE_RE.test(f)).sort();
    if (got.join() !== want.join()) failures.push(`generated files [${got}] differ from expected [${want}]`);
    for (const f of want.filter((x) => got.includes(x))) {
      const a = readFileSync(join(tmp, f));
      const b = readFileSync(join(expectedDir, f));
      if (!a.equals(b)) {
        const al = a.toString("utf8").split("\n");
        const bl = b.toString("utf8").split("\n");
        let i = 0;
        while (i < al.length && al[i] === bl[i]) i++;
        failures.push(`${f} differs from test/expected/${f} at line ${i + 1}:\n  got:      ${al[i]}\n  expected: ${bl[i]}`);
      }
    }
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
  // 3. Malformed vectors fail with the file name and a pointer (Requirement 11.6).
  const schema = new VectorSchema(schemaPath);
  const m = (steps, extra = {}) => ({ id: "bad-01", title: "bad", targets: ["garmin"], kind: "match", steps, ...extra });
  const bad = [
    ["unknown key", "bad.json", m([{ t: 0, do: "button", color: 1 }]), "/steps/0"],
    ["unknown do", "bad.json", m([{ t: 0, do: "dance" }]), "/steps/0/do"],
    ["t backwards", "bad.json", m([{ t: 5, do: "button" }, { t: 4, do: "tick" }]), "/steps/1/t"],
    ["returns on a void do", "bad.json", m([{ t: 0, do: "button", expect: { returns: true } }]), "/steps/0/expect/returns"],
    ["Boolean setting with a Number", "bad.json", m([{ t: 0, do: "setting", key: "scoreOn", value: 1 }]), "/steps/0/value"],
    ["LOST for garmin", "bad.json", m([{ t: 0, do: "tick" }], { final: { endReason: "LOST" } }), "/final/endReason"],
    ["restore for garmin", "bad.json", m([{ t: 0, do: "restore" }]), "/steps/0/do"],
    ["endRecovered for garmin", "bad.json", m([{ t: 0, do: "endRecovered" }]), "/steps/0/do"],
    ["journalFails for garmin", "bad.json", m([{ t: 0, do: "journalFails" }]), "/steps/0/do"],
    ["journal seed for garmin", "bad.json", m([{ t: 0, do: "tick" }], { journal: [{ t: 0, do: "button" }] }), "/journal"],
    ["journal expect for garmin", "bad.json", m([{ t: 0, do: "tick", expect: { journal: [] } }]), "/steps/0/expect/journal"],
    ["bad file name", "Bad_Name.json", m([{ t: 0, do: "tick" }]), ""],
    ["duplicate id", "dup.json", [m([{ t: 0, do: "tick" }]), m([{ t: 0, do: "tick" }])], "/1/id"],
    ["empty file", "empty.json", [], ""],
  ];
  for (const [what, name, data, pointer] of bad) {
    const ids = new Map();
    const { vectors, errors } = checkVectorFile(name, data, schema, ids, null);
    const all = [...errors, ...(errors.length ? [] : generateFile(name, name, vectors).errors)];
    const hit = all.find((e) => e.file === name && (e.pointer ?? "").startsWith(pointer));
    if (!hit) failures.push(`malformed (${what}): expected an error at ${name}#${pointer}, got ${all.map((e) => e.message).join(" | ") || "none"}`);
  }
  return failures;
}

// ---- Main -----------------------------------------------------------------------------

function parseArgs(argv) {
  const o = { mode: "gen" };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => {
      if (i + 1 >= argv.length) usage(`${a} needs a value`);
      return argv[++i];
    };
    if (a === "--check") o.mode = "check";
    else if (a === "--check-records") o.mode = "records";
    else if (a === "--self-test") o.mode = "self-test";
    else if (a === "--vectors") o.vectors = val();
    else if (a === "--out") o.out = val();
    else if (a === "--schema") o.schema = val();
    else if (a === "--records") o.records = val();
    else if (a === "--record-schema") o.recordSchema = val();
    else if (a === "-h" || a === "--help") usage(null);
    else usage(`unknown argument ${a}`);
  }
  return o;
}

function usage(msg) {
  const text = "usage: node tools/vectorgen/gen.mjs [--check | --check-records | --self-test] [--vectors DIR] [--out DIR] [--schema FILE] [--records DIR] [--record-schema FILE]";
  if (msg) {
    console.error(`gen.mjs: ${msg}\n${text}`);
    process.exit(2);
  }
  console.log(text);
  process.exit(0);
}

function main() {
  const o = parseArgs(process.argv.slice(2));
  const schemaPath = abs(o.schema ?? DEFAULTS.schema);
  let res;
  if (o.mode === "self-test") {
    const failures = selfTest(schemaPath);
    for (const f of failures) console.error(`FAIL ${f}`);
    console.log(failures.length ? `SELF-TEST FAILED (${failures.length})` : "SELF-TEST PASSED");
    process.exit(failures.length ? 1 : 0);
  } else if (o.mode === "records") {
    try {
      res = checkRecords({ recordsDir: abs(o.records ?? DEFAULTS.records), recordSchemaPath: abs(o.recordSchema ?? DEFAULTS.recordSchema) });
    } catch (e) {
      res = { errors: [e], lines: [] };
    }
  } else {
    res = run({
      vectorsDir: abs(o.vectors ?? DEFAULTS.vectors),
      schemaPath,
      outDir: o.mode === "gen" ? abs(o.out ?? DEFAULTS.out) : null,
      sharedDir: join(ROOT, "shared"),
    });
  }
  for (const l of res.lines) console.log(l);
  for (const e of res.errors) console.error(`ERROR ${e.message}`);
  process.exit(res.errors.length ? 1 : 0);
}

// Compare real paths: import.meta.url is resolved through symlinks (e.g. /home ->
// /local/home), process.argv[1] is not, and a mismatch would silently do nothing.
const realOrSelf = (p) => {
  try {
    return realpathSync(p);
  } catch {
    return resolve(p);
  }
};
if (process.argv[1] && realOrSelf(process.argv[1]) === realOrSelf(fileURLToPath(import.meta.url))) main();
