#!/usr/bin/env node
// FIT check (task 13.2, Requirement 9.7): decodes a FIT file exported from the
// watch and checks it against docs/fit-schema.md.
//
//   node tools/fit-check/check.mjs <file.fit> [--periods N] [--score on|off]
//   node tools/fit-check/check.mjs --self-test
//
// Exit codes: 0 all checks pass, 1 at least one check failed, 2 usage or read error.

import { readFileSync } from "node:fs";
import { Decoder, Encoder, Profile, Stream } from "@garmin/fitsdk";

// docs/fit-schema.md. Ids and names are fixed forever.
const SCHEMA = {
  period: { id: 0, mesg: "lap", min: 1, max: 4 },
  stoppage_time: { id: 1, mesg: "lap", min: 0, max: 65535 },
  half_length: { id: 2, mesg: "session", min: 1, max: 60 },
  num_periods: { id: 3, mesg: "session", min: 1, max: 4 },
  position: { id: 4, mesg: "session", min: 0, max: 4 },
  home_score: { id: 5, mesg: "session", min: 0, max: 255 },
  away_score: { id: 6, mesg: "session", min: 0, max: 255 },
  // Knockout fields, created only when Knockout At Kickoff is on.
  et_length: { id: 7, mesg: "session", min: 0, max: 30 },
  pen_home: { id: 8, mesg: "session", min: 0, max: 30 },
  pen_away: { id: 9, mesg: "session", min: 0, max: 30 },
};

const KNOCKOUT_FIELDS = ["et_length", "pen_home", "pen_away"];
const ET_PERIODS = [3, 4];
const KNOCKOUT_NUM_PERIODS = 2;
// uint8 invalid value. A decoder may keep it, report null or drop the field,
// so 255, null and missing all mean "Shootout not played".
const PEN_NOT_PLAYED = 255;
const penNotPlayed = (v) => v == null || v === PEN_NOT_PLAYED;
const validEtLength = (v) => v === 0 || (Number.isInteger(v) && v >= 5 && v <= 30);

const MAX_MEAN_INTERVAL_S = 1.5;
const MIN_POSITION_SHARE = 0.8;

const USAGE = `Usage:
  node tools/fit-check/check.mjs <file.fit> [--periods N] [--score on|off]
  node tools/fit-check/check.mjs --self-test

  --periods N     Periods played (1..4). Default: the number of distinct lap
                  period values (must be 1..k).
  --score on|off  Whether score tracking was on at match start. If omitted,
                  home_score/away_score are reported as info only.`;

class UsageError extends Error {}

function parseArgs(argv) {
  const opts = { file: null, periods: null, score: null, selfTest: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--self-test") opts.selfTest = true;
    else if (a === "-h" || a === "--help") throw new UsageError("");
    else if (a === "--periods") {
      const n = Number(argv[++i]);
      if (!Number.isInteger(n) || n < 1 || n > 4) throw new UsageError("--periods needs an integer 1..4");
      opts.periods = n;
    } else if (a === "--score") {
      const v = argv[++i];
      if (v !== "on" && v !== "off") throw new UsageError("--score needs on or off");
      opts.score = v;
    } else if (a.startsWith("--")) throw new UsageError(`unknown option ${a}`);
    else if (opts.file == null) opts.file = a;
    else throw new UsageError(`unexpected argument ${a}`);
  }
  if (!opts.selfTest && opts.file == null) throw new UsageError("missing FIT file");
  return opts;
}

// Decodes bytes. Returns { messages, errors, integrity }.
function decode(bytes) {
  const stream = Stream.fromBuffer(Buffer.from(bytes));
  if (!Decoder.isFIT(stream)) return { messages: {}, errors: ["not a FIT file"], integrity: false };
  const decoder = new Decoder(stream);
  const integrity = decoder.checkIntegrity();
  const { messages, errors } = decoder.read();
  return { messages, errors, integrity };
}

// The decoder puts developer values in `message.developerFields`, keyed by the
// `key` of the matching fieldDescriptionMesg. This maps them to field names.
function devFieldsByName(mesg, keyToName) {
  const out = {};
  for (const [key, value] of Object.entries(mesg.developerFields ?? {})) {
    const name = keyToName.get(Number(key)) ?? `key${key}`;
    out[name] = Array.isArray(value) && value.length === 1 ? value[0] : value;
  }
  return out;
}

const asString = (v) => (Array.isArray(v) ? v.join("") : v);
const ms = (t) => (t instanceof Date ? t.getTime() : Number(t));
const inRange = (v, f) => Number.isInteger(v) && v >= f.min && v <= f.max;

// Runs every check. Returns [{ status: "PASS"|"FAIL"|"INFO", name, reason }].
function runChecks(decoded, opts = {}) {
  const results = [];
  const add = (status, name, reason) => results.push({ status, name, reason });
  const { messages: m, errors, integrity } = decoded;

  if (errors.length > 0 || !integrity) {
    add("FAIL", "file", `integrity=${integrity}, ${errors.length} decode error(s): ${errors.map(String).join("; ")}`);
  } else {
    add("PASS", "file", "header, size and CRC are valid");
  }
  if (Object.keys(m).length === 0) return results;

  const sessions = m.sessionMesgs ?? [];
  const laps = m.lapMesgs ?? [];
  const records = m.recordMesgs ?? [];
  const events = m.eventMesgs ?? [];
  const descs = m.fieldDescriptionMesgs ?? [];

  const keyToName = new Map(descs.map((d) => [d.key, asString(d.fieldName)]));
  const session = sessions[0];
  const sessionDev = session ? devFieldsByName(session, keyToName) : {};

  // 1. Sport.
  const sessionSport = session?.sport;
  const sportMesgSport = (m.sportMesgs ?? [])[0]?.sport;
  const sport = sessionSport ?? sportMesgSport;
  if (sport === "soccer") add("PASS", "sport", `sport = soccer (${sessionSport != null ? "session" : "sport message"})`);
  else add("FAIL", "sport", `sport = ${sport ?? "missing"} (session: ${sessionSport ?? "-"}, sport message: ${sportMesgSport ?? "-"})`);

  // 2. Records: mean interval while the timer runs, and positions.
  const timerEvents = events.filter((e) => e.event === "timer");
  const stopTimes = timerEvents.filter((e) => e.eventType !== "start").map((e) => ms(e.timestamp));
  const times = records.map((r) => ms(r.timestamp)).filter(Number.isFinite).sort((a, b) => a - b);
  if (times.length < 2) {
    add("FAIL", "records", `${records.length} record(s), need at least 2`);
  } else {
    // Skip gaps that contain a timer stop (pauses and the halftime break write no records).
    let sum = 0, n = 0, skipped = 0;
    for (let i = 1; i < times.length; i++) {
      const a = times[i - 1], b = times[i];
      if (stopTimes.some((s) => s >= a && s < b)) { skipped++; continue; }
      sum += b - a; n++;
    }
    const mean = n > 0 ? sum / n / 1000 : Infinity;
    const withPos = records.filter((r) => r.positionLat != null && r.positionLong != null).length;
    const share = withPos / records.length;
    const detail = `${records.length} records, mean interval ${mean.toFixed(2)} s over ${n} gaps (${skipped} skipped at timer stops), ${(share * 100).toFixed(0)}% with position`;
    if (mean <= MAX_MEAN_INTERVAL_S && share >= MIN_POSITION_SHARE) add("PASS", "records", detail);
    else add("FAIL", "records", `${detail}; need mean <= ${MAX_MEAN_INTERVAL_S} s and >= ${MIN_POSITION_SHARE * 100}% with position`);
  }

  // 3. Lap count = Periods played (Req 8.11). A match can end early (End
  // Match), so Periods played is --periods, else the highest lap `period`,
  // where the distinct values must be 1..k with no gaps (5b checks the order).
  // num_periods is the configured number of regulation Periods; laps above it
  // are Extra Time.
  const lapPeriods = laps.map((l) => devFieldsByName(l, keyToName).period);
  const distinct = [...new Set(lapPeriods.filter(Number.isInteger))].sort((a, b) => a - b);
  const contiguous = distinct.length > 0 && distinct.every((p, i) => p === i + 1);
  const configured = sessionDev.num_periods;
  let periods = null, source;
  if (opts.periods != null) { periods = opts.periods; source = "--periods"; }
  else if (contiguous) { periods = distinct[distinct.length - 1]; source = `highest lap period, periods ${distinct.join(",")}`; }
  if (periods == null) {
    add("FAIL", "laps", `${laps.length} lap(s), Periods played unknown: lap periods [${lapPeriods.join(", ")}] are not 1..k (pass --periods)`);
  } else if (laps.length === periods) add("PASS", "laps", `${laps.length} lap(s) = ${periods} Periods played (${source})`);
  else add("FAIL", "laps", `${laps.length} lap(s), expected ${periods} (${source})`);
  if (Number.isInteger(configured) && periods != null && periods > configured) {
    add("INFO", "laps", `num_periods = ${configured} (regulation) + ${periods - configured} Extra Time lap(s)`);
  } else if (Number.isInteger(configured) && configured !== periods) {
    add("INFO", "laps", `num_periods = ${configured} (configured) differs from Periods played ${periods ?? "unknown"}`);
  }

  // 4. Timer events.
  const starts = timerEvents.filter((e) => e.eventType === "start").length;
  const stops = timerEvents.length - starts;
  if (starts > 0 && stops > 0) add("PASS", "timer events", `${starts} start, ${stops} stop`);
  else add("FAIL", "timer events", `${starts} start, ${stops} stop; need at least one of each`);

  // 5. Developer fields.
  // 5a. Descriptions use the schema ids.
  const badIds = descs
    .map((d) => [asString(d.fieldName), d.fieldDefinitionNumber])
    .filter(([name, id]) => SCHEMA[name] != null && SCHEMA[name].id !== id)
    .map(([name, id]) => `${name} has id ${id}, expected ${SCHEMA[name].id}`);
  const unknown = descs.map((d) => asString(d.fieldName)).filter((n) => SCHEMA[n] == null);
  if (badIds.length > 0) add("FAIL", "field ids", badIds.join("; "));
  else add("PASS", "field ids", `${descs.length} field description(s) match docs/fit-schema.md`);
  if (unknown.length > 0) add("INFO", "field ids", `fields not in the schema: ${unknown.join(", ")}`);

  // 5b. Lap fields: period 1..4 strictly increasing, stoppage_time present.
  const lapDev = laps.map((l) => devFieldsByName(l, keyToName));
  const lapProblems = [];
  lapDev.forEach((d, i) => {
    if (!inRange(d.period, SCHEMA.period)) lapProblems.push(`lap ${i + 1} period = ${d.period}`);
    if (!inRange(d.stoppage_time, SCHEMA.stoppage_time)) lapProblems.push(`lap ${i + 1} stoppage_time = ${d.stoppage_time}`);
    if (i > 0 && !(d.period > lapDev[i - 1].period)) lapProblems.push(`lap ${i + 1} period ${d.period} not above ${lapDev[i - 1].period}`);
  });
  if (laps.length === 0) lapProblems.push("no laps");
  const lapSummary = lapDev.map((d) => `${d.period}/${d.stoppage_time}s`).join(", ");
  if (lapProblems.length === 0) add("PASS", "lap fields", `period/stoppage_time: ${lapSummary}`);
  else add("FAIL", "lap fields", lapProblems.join("; "));

  // 5c. Session fields.
  if (!session) {
    add("FAIL", "session fields", "no session message");
  } else {
    const probs = ["half_length", "num_periods", "position"]
      .filter((n) => !inRange(sessionDev[n], SCHEMA[n]))
      .map((n) => `${n} = ${sessionDev[n] ?? "missing"} (want ${SCHEMA[n].min}..${SCHEMA[n].max})`);
    const summary = `half_length=${sessionDev.half_length}, num_periods=${sessionDev.num_periods}, position=${sessionDev.position}`;
    if (probs.length === 0) add("PASS", "session fields", summary);
    else add("FAIL", "session fields", probs.join("; "));
  }

  // 5d. Score fields, present iff score tracking was on.
  const home = sessionDev.home_score, away = sessionDev.away_score;
  const scoreText = `home_score=${home ?? "absent"}, away_score=${away ?? "absent"}`;
  if (opts.score == null) add("INFO", "score fields", `${scoreText} (pass --score on|off to check)`);
  else if (opts.score === "on") {
    if (inRange(home, SCHEMA.home_score) && inRange(away, SCHEMA.away_score)) add("PASS", "score fields", scoreText);
    else add("FAIL", "score fields", `${scoreText}; --score on needs both 0..255`);
  } else {
    const described = descs.some((d) => ["home_score", "away_score"].includes(asString(d.fieldName)));
    if (home == null && away == null && !described) add("PASS", "score fields", "absent, as expected with --score off");
    else add("FAIL", "score fields", `${scoreText}${described ? ", described in the file" : ""}; --score off needs them absent`);
  }

  // 5e. Extra Time laps and knockout fields (Req 8.1, 8.6, 8.8, 8.10, 8.11).
  // A field exists if the file describes it or the session carries a value
  // (a 255 pen value may be dropped by the decoder, leaving only the description).
  const describedNames = new Set(descs.map((d) => asString(d.fieldName)));
  const present = KNOCKOUT_FIELDS.filter((n) => describedNames.has(n) || sessionDev[n] != null);
  const etLaps = Number.isInteger(configured) ? lapDev.filter((d) => Number.isInteger(d.period) && d.period > configured) : [];
  const etLapPeriods = etLaps.map((d) => d.period);
  const koProbs = [];
  if (etLapPeriods.some((p) => !ET_PERIODS.includes(p))) {
    koProbs.push(`Extra Time lap period(s) ${etLapPeriods.join(",")}, only ${ET_PERIODS.join(" and ")} allowed`);
  }
  // Regulation-only files keep num_periods 1..4 (5c); a knockout file or one
  // with Extra Time laps must have num_periods = 2 (Req 8.8).
  if ((present.length > 0 || etLaps.length > 0) && configured !== KNOCKOUT_NUM_PERIODS) {
    koProbs.push(`num_periods = ${configured ?? "missing"}, need ${KNOCKOUT_NUM_PERIODS} with knockout fields or Extra Time laps`);
  }
  const et = sessionDev.et_length, ph = sessionDev.pen_home, pa = sessionDev.pen_away;
  const show = (n) => (present.includes(n) ? `${sessionDev[n] ?? "null"}` : "absent");
  const koText = `et_length=${show("et_length")}, pen_home=${show("pen_home")}, pen_away=${show("pen_away")}, Extra Time laps [${etLapPeriods.join(",")}]`;
  if (present.length > 0) {
    if (present.length < KNOCKOUT_FIELDS.length) {
      koProbs.push(`missing ${KNOCKOUT_FIELDS.filter((n) => !present.includes(n)).join(", ")}; all three or none`);
    }
    if (present.includes("et_length")) {
      if (!validEtLength(et)) koProbs.push(`et_length = ${et ?? "null"} (want 0 or 5..30)`);
      else if ((et > 0) !== (etLaps.length > 0)) {
        koProbs.push(et > 0 ? `et_length = ${et} but no Extra Time laps` : "Extra Time laps but et_length = 0");
      }
    }
    const bothNotPlayed = penNotPlayed(ph) && penNotPlayed(pa);
    const bothPlayed = inRange(ph, SCHEMA.pen_home) && inRange(pa, SCHEMA.pen_away);
    if (!bothNotPlayed && !bothPlayed) {
      koProbs.push(`pen_home = ${ph ?? "null"}, pen_away = ${pa ?? "null"} (want both not played (255/null) or both 0..30)`);
    }
  }
  if (koProbs.length > 0) add("FAIL", "knockout fields", `${koText}; ${koProbs.join("; ")}`);
  else if (present.length === 0) add("PASS", "knockout fields", `absent (Knockout off at kickoff), Extra Time laps [${etLapPeriods.join(",")}]`);
  else add("PASS", "knockout fields", `${koText}${penNotPlayed(ph) ? ", no Shootout" : ", Shootout played"}`);

  // 5f. No record-level developer fields (Requirement 9.5).
  const recordsWithDev = records.filter((r) => Object.keys(r.developerFields ?? {}).length > 0).length;
  if (recordsWithDev === 0) add("PASS", "record fields", "no developer fields on records");
  else add("FAIL", "record fields", `${recordsWithDev} record(s) carry developer fields`);

  return results;
}

function printResults(results) {
  for (const r of results) console.log(`${r.status.padEnd(4)}  ${r.name}: ${r.reason}`);
  const failed = results.filter((r) => r.status === "FAIL").length;
  console.log(failed === 0 ? "\nAll checks passed." : `\n${failed} check(s) failed.`);
  return failed;
}

// ---------------------------------------------------------------------------
// Self-test: encodes a synthetic two-half soccer activity like the watch app
// writes it, then runs the checks on it.

const FIT_TYPES = { uint8: 2, uint16: 132 };
const SCHEMA_TYPES = {
  period: "uint8", stoppage_time: "uint16", half_length: "uint8", num_periods: "uint8", position: "uint8",
  home_score: "uint8", away_score: "uint8", et_length: "uint8", pen_home: "uint8", pen_away: "uint8",
};
const SCHEMA_UNITS = { stoppage_time: "s", half_length: "min", et_length: "min" };

// et: number of Extra Time halves played (laps 3, 4), or an array of lap
// periods to write after the regulation laps (e.g. [4] for laps 1, 2, 4).
// knockout: { etLength, pen: [h, a] | null, fields, numPeriods, penMissing } writes
// fields 7..9 like the watch does with Knockout At Kickoff on; pen null writes 255
// (Shootout not played). Without it they are absent. fields limits which knockout
// fields are described and written, numPeriods overrides num_periods, and
// penMissing describes the pen fields but writes no pen values.
function encodeSynthetic({ score = true, recordDevField = false, played = 2, et = 0, knockout = null } = {}) {
  const devId = { developerDataIndex: 0, applicationId: Array(16).fill(0).map((_, i) => i + 1) };
  const koFields = knockout ? knockout.fields ?? KNOCKOUT_FIELDS : [];
  const names = Object.keys(SCHEMA).filter((n) =>
    KNOCKOUT_FIELDS.includes(n) ? koFields.includes(n) : score || !n.endsWith("_score"));
  const encoder = new Encoder();
  const start = new Date("2026-01-10T10:00:00Z");
  const at = (s) => new Date(start.getTime() + s * 1000);
  const write = (mesgNum, mesg) => encoder.onMesg(mesgNum, mesg);

  write(Profile.MesgNum.FILE_ID, { type: "activity", manufacturer: "development", product: 1, timeCreated: start });
  write(Profile.MesgNum.DEVELOPER_DATA_ID, devId);
  for (const name of names) {
    const desc = {
      developerDataIndex: 0,
      fieldDefinitionNumber: SCHEMA[name].id,
      fitBaseTypeId: FIT_TYPES[SCHEMA_TYPES[name]],
      fieldName: name,
      units: SCHEMA_UNITS[name] ?? "",
    };
    write(Profile.MesgNum.FIELD_DESCRIPTION, desc);
    encoder.addDeveloperField(name, devId, desc);
  }

  // Two 300 s halves, a 120 s halftime break with the timer stopped. With
  // played = 1 the match ends after the first half (End Match).
  // Extra Time halves of 150 s follow a 120 s break, then a 60 s break.
  const etSlots = [[840, 990, 5], [1050, 1200, 20]];
  const etPeriods = Array.isArray(et) ? et : ET_PERIODS.slice(0, et);
  const halves = [[0, 300, 1, 12], [420, 720, 2, 45]].slice(0, played)
    .concat(etPeriods.map((p, i) => [etSlots[i][0], etSlots[i][1], p, etSlots[i][2]]));
  const end = halves[halves.length - 1][1];
  const timer = halves.reduce((t, [from, to]) => t + to - from, 0);
  for (const [from, to, period, stoppage] of halves) {
    write(Profile.MesgNum.EVENT, { timestamp: at(from), event: "timer", eventType: "start" });
    for (let s = from; s < to; s++) {
      const rec = { timestamp: at(s), positionLat: 495000000 + s, positionLong: -1500000 + s, heartRate: 150 };
      if (recordDevField) rec.developerFields = { period };
      write(Profile.MesgNum.RECORD, rec);
    }
    write(Profile.MesgNum.EVENT, { timestamp: at(to), event: "timer", eventType: "stopAll" });
    write(Profile.MesgNum.LAP, {
      timestamp: at(to), startTime: at(from), totalElapsedTime: to - from, totalTimerTime: to - from,
      sport: "soccer", developerFields: { period, stoppage_time: stoppage },
    });
  }

  const sessionDev = { half_length: 45, num_periods: 2, position: 3 };
  if (score) Object.assign(sessionDev, { home_score: 2, away_score: 1 });
  if (knockout) {
    if (knockout.numPeriods != null) sessionDev.num_periods = knockout.numPeriods;
    const values = { et_length: knockout.etLength ?? 0 };
    if (!knockout.penMissing) {
      values.pen_home = knockout.pen ? knockout.pen[0] : PEN_NOT_PLAYED;
      values.pen_away = knockout.pen ? knockout.pen[1] : PEN_NOT_PLAYED;
    }
    for (const n of koFields) if (values[n] != null) sessionDev[n] = values[n];
  }
  write(Profile.MesgNum.SESSION, {
    timestamp: at(end), startTime: start, totalElapsedTime: end, totalTimerTime: timer,
    sport: "soccer", subSport: "generic", numLaps: halves.length, firstLapIndex: 0, developerFields: sessionDev,
  });
  write(Profile.MesgNum.ACTIVITY, { timestamp: at(end), totalTimerTime: timer, numSessions: 1, type: "manual" });
  return encoder.close();
}

function selfTest() {
  const cases = [
    { title: "score on, --score on", file: { score: true }, opts: { score: "on" }, expectFail: [] },
    { title: "score off, --score off", file: { score: false }, opts: { score: "off" }, expectFail: [] },
    { title: "score on, --score off", file: { score: true }, opts: { score: "off" }, expectFail: ["score fields"] },
    { title: "--periods 3 on a 2-lap file", file: { score: true }, opts: { periods: 3 }, expectFail: ["laps"] },
    { title: "1 lap with num_periods=2 (ended after period 1)", file: { score: true, played: 1 }, opts: {}, expectFail: [], expectInfo: "num_periods = 2" },
    { title: "record-level developer field", file: { score: true, recordDevField: true }, opts: {}, expectFail: ["record fields"] },
    // Extra Time and Shootout (Req 8.6, 8.10, 8.11).
    { title: "no knockout fields, 2 laps", file: {}, opts: {}, expectFail: [],
      expectReason: ["knockout fields", "absent (Knockout off at kickoff)"] },
    { title: "knockout fields, 2 Extra Time laps, Shootout 4-3", file: { et: 2, knockout: { etLength: 15, pen: [4, 3] } },
      opts: {}, expectFail: [], expectInfo: "2 Extra Time lap(s)", expectReason: ["knockout fields", "Shootout played"] },
    { title: "knockout fields, not played (et_length 0, pens 255 written)", file: { knockout: { etLength: 0, pen: null } },
      opts: {}, expectFail: [], expectReason: ["knockout fields", "no Shootout"] },
    { title: "knockout fields, pens described but no values", file: { knockout: { etLength: 0, penMissing: true } },
      opts: {}, expectFail: [], expectReason: ["knockout fields", "no Shootout"] },
    { title: "one pen field only", file: { knockout: { etLength: 0, pen: [4, 3], fields: ["et_length", "pen_home"] } },
      opts: {}, expectFail: ["knockout fields"] },
    { title: "et_length 40", file: { et: 2, knockout: { etLength: 40, pen: null } }, opts: {}, expectFail: ["knockout fields"] },
    { title: "laps 1, 2, 4", file: { et: [4], knockout: { etLength: 15, pen: null } }, opts: {}, expectFail: ["laps"] },
    { title: "et_length 15 with no Extra Time laps", file: { knockout: { etLength: 15, pen: null } }, opts: {}, expectFail: ["knockout fields"] },
    { title: "knockout fields with num_periods 4", file: { knockout: { etLength: 0, pen: null, numPeriods: 4 } },
      opts: {}, expectFail: ["knockout fields"] },
  ];
  let bad = 0;
  for (const c of cases) {
    const results = runChecks(decode(encodeSynthetic(c.file)), c.opts);
    const failed = [...new Set(results.filter((r) => r.status === "FAIL").map((r) => r.name))].sort();
    const infoOk = c.expectInfo == null || results.some((r) => r.status === "INFO" && r.reason.includes(c.expectInfo));
    // expectReason: [check name, text] that a PASS result of that check must contain.
    const reasonOk = c.expectReason == null
      || results.some((r) => r.status === "PASS" && r.name === c.expectReason[0] && r.reason.includes(c.expectReason[1]));
    const ok = infoOk && reasonOk && JSON.stringify(failed) === JSON.stringify([...c.expectFail].sort());
    if (!ok) bad++;
    console.log(`${ok ? "PASS" : "FAIL"}  self-test ${c.title}: failing checks [${failed.join(", ")}], expected [${c.expectFail.join(", ")}]`);
    if (!infoOk) console.log(`        missing INFO containing "${c.expectInfo}"`);
    if (!reasonOk) console.log(`        missing PASS ${c.expectReason[0]} containing "${c.expectReason[1]}"`);
    if (!ok || c === cases[0] || c.expectInfo || c.expectFail.length > 0) for (const r of results) console.log(`        ${r.status} ${r.name}: ${r.reason}`);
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
  if (opts.selfTest) return selfTest() === 0 ? 0 : 1;

  let bytes;
  try {
    bytes = readFileSync(opts.file);
  } catch (e) {
    console.error(`error: cannot read ${opts.file}: ${e.code ?? e.message}`);
    return 2;
  }
  console.log(`FIT check: ${opts.file}\n`);
  return printResults(runChecks(decode(bytes), opts)) === 0 ? 0 : 1;
}

process.exitCode = main();
