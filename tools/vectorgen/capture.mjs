#!/usr/bin/env node
// Reads a capture run log (tools/vectorgen/capture.sh), prints every mismatch
// as "<id> step <n> <what>: expected <X> got <Y>", and writes a suggested copy
// of the vector file with the actual values filled in. Never writes the vector.
//
//   node tools/vectorgen/capture.mjs <vector.json> <run.log> <suggested.json> <garmin core dir>
//
// Match vectors log "<id> step <n> ..." or "<id> final ..."; table kinds log
// "<id> case <n> ...". Enum ordinals are translated with the enum order in
// MatchState.mc, Periods.mc, InputPolicy.mc and Shootout.mc. Mismatches it
// cannot turn into JSON (periodStats.size, a pens object against null,
// settings writes and store lines) are printed with "MANUAL" and left unchanged.
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const [vecPath, logPath, outPath, coreDir] = process.argv.slice(2);
if (!coreDir) {
  console.error("usage: capture.mjs <vector.json> <run.log> <suggested.json> <garmin core dir>");
  process.exit(2);
}

function enumNames(file, name) {
  const m = readFileSync(join(coreDir, file), "utf8").match(new RegExp(`enum\\s+${name}\\s*\\{([^}]*)\\}`));
  if (!m) throw new Error(`enum ${name} not found in ${file}`);
  return m[1].split(",").map((s) => s.trim()).filter(Boolean);
}
const ENUMS = {
  state: enumNames("MatchState.mc", "Id"),
  endReason: enumNames("MatchState.mc", "EndReason"),
  breakKind: enumNames("Periods.mc", "BreakKind"),
  kind: enumNames("Periods.mc", "Kind"),
  endKind: enumNames("Periods.mc", "EndKind"),
  onTap: enumNames("InputPolicy.mc", "Action"),
  winner: enumNames("Shootout.mc", "Winner"),
};
const enumValue = (name, got) => {
  const names = ENUMS[name];
  const i = Number(got);
  return Number.isInteger(i) && i >= 0 && i < names.length ? names[i] : undefined;
};

const data = JSON.parse(readFileSync(vecPath, "utf8"));
const vectors = Array.isArray(data) ? data : [data];
const byId = new Map(vectors.map((v) => [v.id, v]));

const num = (s) => (s === "null" ? null : Number(s));
const bool = (s) => (s === "null" ? null : s === "true");
const float = (s) => (s === "null" ? null : Math.round(parseFloat(s) * 1000) / 1000);

// Returns [path within the expect object, JSON value] or null when manual.
function convert(what, got) {
  let m;
  if ((m = what.match(/^(state|endReason|breakKind) \(.*\)$/))) {
    if (got === "null") return [[m[1]], null];
    const names = ENUMS[m[1]];
    const i = Number(got);
    return Number.isInteger(i) && i >= 0 && i < names.length ? [[m[1]], names[i]] : null;
  }
  if (what === "pens" && got === "none") return [["pens"], null];
  if (/^gps \(/.test(what)) return [["gps"], got === "true" ? "on" : "off"];
  if (what === "recorder") return [["recorder"], got === "" || got === "null" ? [] : got.split(",")];
  if (["returns", "locked", "endHalfDue", "isLastPeriod", "offersExtraTime"].includes(what)) return [[what], bool(got)];
  if ((m = what.match(/^(alerts|facts|pens)\.(\w+)$/))) return [[m[1], m[2]], num(got)];
  if ((m = what.match(/^periodStats\[(\d+)\]\.(\w+)$/))) {
    const f = m[2];
    return [["periodStats", Number(m[1]), f], f === "distanceM" || f === "maxSpeedMps" ? float(got) : num(got)];
  }
  if (/^\w+$/.test(what) && what !== "pens" && !what.includes(".")) return [[what], num(got)];
  return null;
}

// Table kinds: returns [path within the case object, JSON value] or null when
// manual (settings `writes` and `store <key>` lines).
const SETTINGS_BOOL = new Set(["scoreOn", "remindOff", "clockDown", "knockout"]);
function convertCase(kind, what, got) {
  let m;
  const en = (name) => {
    const v = enumValue(name, got);
    return v === undefined ? null : v;
  };
  switch (kind) {
    case "tap": {
      const v = en("onTap");
      return v === null ? null : [["expect"], v];
    }
    case "swipe":
      return [["expect"], num(got)];
    case "back":
    case "consumesUnmapped":
      return [["expect"], bool(got)];
    case "periods":
      if ((m = what.match(/^(kind|breakKind|endKind) \(.*\)$/))) {
        const v = en(m[1]);
        return v === null ? null : [["expect", m[1]], v];
      }
      if (what === "label") return [["expect", "label"], got];
      if (what === "lengthMin") return [["expect", "lengthMin"], num(got)];
      return [["expect", what], bool(got)];
    case "format":
      if (what === "displayClockMs") return [["expect"], num(got)];
      if (what === "isCountingDown") return [["expect"], bool(got)];
      return [["expect"], got];
    case "scoreLine":
      return [["expect"], got === "null" ? null : got];
    case "units":
      return [["expect"], got === "null" ? null : Math.round(parseFloat(got) * 1e6) / 1e6];
    case "hrZones":
      return [["expect", "zone"], num(got)];
    case "settingsLoad":
    case "settingsSet": {
      if (/ returns$/.test(what)) return [["expect", "returns"], bool(got)];
      if (what === "writes" || what.startsWith("store ")) return null;
      const v = SETTINGS_BOOL.has(what) ? bool(got) : num(got);
      return kind === "settingsLoad" ? [["expect", what], v] : [["expect", "values", what], v];
    }
    case "shootout":
      if ((m = what.match(/^ops\[(\d+)\] returns$/))) return [["ops", Number(m[1]), "returns"], bool(got)];
      if (/^winner \(.*\)$/.test(what)) {
        const v = en("winner");
        return v === null ? null : [["expect", "winner"], v];
      }
      if (what === "decided") return [["expect", "decided"], bool(got)];
      return [["expect", what], num(got)];
    default:
      return null;
  }
}
const LINE = /([a-z0-9]+(?:-[a-z0-9]+)*) (step (\d+)|final|case (\d+)) (.+?): expected (.*?), got (.*?)(?: \(tolerance [^)]*\))?\s*$/;
const seen = new Set();
let count = 0;
let manual = 0;
for (const raw of readFileSync(logPath, "utf8").split("\n")) {
  const m = raw.match(LINE);
  if (!m || !byId.has(m[1])) continue;
  const [, id, where, step, caseNo, what, want, got] = m;
  const key = `${id}|${where}|${what}`;
  if (seen.has(key)) continue;
  seen.add(key);
  count++;
  const v = byId.get(id);
  let target;
  let conv;
  if (caseNo !== undefined) {
    target = v.cases?.[Number(caseNo)];
    conv = target ? convertCase(v.kind, what, got) : null;
  } else {
    target = step !== undefined ? v.steps[Number(step)]?.expect : v.final;
    conv = target ? convert(what, got) : null;
  }
  if (!conv) {
    manual++;
    console.log(`${id} ${where} ${what}: expected ${want} got ${got}   MANUAL`);
    continue;
  }
  const [path, value] = conv;
  let o = target;
  for (const p of path.slice(0, -1)) o = o[p];
  o[path[path.length - 1]] = value;
  console.log(`${id} ${where} ${what}: expected ${want} got ${got}   -> ${JSON.stringify(value)}`);
}

// Compact layout: one line per top-level key, step and case.
function format(d) {
  // Float-valued keys keep a ".0" so the file reads as the Core types.
  const FLOATS = new Set(["distanceM", "speedMps", "maxSpeedMps", "float"]);
  const one = (v, k) => {
    if (Array.isArray(v)) return `[${v.map((x) => one(x)).join(", ")}]`;
    if (v !== null && typeof v === "object") {
      const e = Object.entries(v);
      return e.length ? `{ ${e.map(([kk, x]) => `${JSON.stringify(kk)}: ${one(x, kk)}`).join(", ")} }` : "{}";
    }
    if (FLOATS.has(k) && Number.isInteger(v)) return `${v}.0`;
    return JSON.stringify(v);
  };
  const vec = (v, ind) => {
    const keys = Object.entries(v).map(([k, x]) => {
      if (Array.isArray(x) && (k === "steps" || k === "cases")) {
        return `${ind}  ${JSON.stringify(k)}: [\n${x.map((s) => `${ind}    ${one(s)}`).join(",\n")}\n${ind}  ]`;
      }
      return `${ind}  ${JSON.stringify(k)}: ${one(x)}`;
    });
    return `${ind}{\n${keys.join(",\n")}\n${ind}}`;
  };
  return Array.isArray(d) ? `[\n${d.map((v) => vec(v, "  ")).join(",\n")}\n]` : vec(d, "");
}

const result = readFileSync(logPath, "utf8").match(/^(PASSED|FAILED) \(passed=\d+, failed=\d+, errors=\d+\)/m);
console.log(`CAPTURE ${count} mismatch(es), ${manual} manual; simulator: ${result ? result[0] : "no result"}`);
if (count === 0) {
  console.log("No mismatches: the vector matches the Garmin core. No suggestion written.");
} else {
  writeFileSync(outPath, format(data) + "\n");
  console.log(`Suggested vector (review before copying; formatting is not preserved): ${outPath}`);
}
