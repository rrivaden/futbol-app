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
  et_length: { id: 7, mesg: "session", min: 0, max: 60 },
  pen_home: { id: 8, mesg: "session", min: 0, max: 30 },
  pen_away: { id: 9, mesg: "session", min: 0, max: 30 },
  // Playing Time and Sideline time, always created (in-match-focus-loss-hardening).
  // Files from before that fix have none of them.
  playing_time: { id: 10, mesg: "lap", min: 0, max: 65535 },
  sideline_time: { id: 11, mesg: "lap", min: 0, max: 65535 },
  total_playing_time: { id: 12, mesg: "session", min: 0, max: 65535 },
  total_sideline_time: { id: 13, mesg: "session", min: 0, max: 65535 },
};

const TIME_FIELDS = ["playing_time", "sideline_time", "total_playing_time", "total_sideline_time"];
const KNOCKOUT_FIELDS = ["et_length", "pen_home", "pen_away"];
const ET_PERIODS = [3, 4];
const KNOCKOUT_NUM_PERIODS = 2;
// uint8 invalid value. A decoder may keep it, report null or drop the field,
// so 255, null and missing all mean "Shootout not played".
const PEN_NOT_PLAYED = 255;
const penNotPlayed = (v) => v == null || v === PEN_NOT_PLAYED;
// ET Length is 1..Half Length, so et_length is 0 or 1..half_length (at most
// the schema max when half_length is missing or out of range).
const etLengthMax = (half) => (inRange(half, SCHEMA.half_length) ? half : SCHEMA.et_length.max);
const validEtLength = (v, half) => v === 0 || (Number.isInteger(v) && v >= 1 && v <= etLengthMax(half));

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

  const describedNames = new Set(descs.map((d) => asString(d.fieldName)));
  const lapDev = laps.map((l) => devFieldsByName(l, keyToName));
  // Time fields 10..13: none (file from before the fix), all four, or a broken file.
  const timeDescribed = TIME_FIELDS.filter((n) => describedNames.has(n));
  const hasTimeFields = timeDescribed.length === TIME_FIELDS.length;

  // 1. Sport. Watches with no soccer profile record Training / Cardio Training;
  // running means the firmware fell back to its Run profile.
  const sportMesg = (m.sportMesgs ?? [])[0];
  const sessionSport = session?.sport;
  const sport = sessionSport ?? sportMesg?.sport;
  const subSport = (sessionSport != null ? session?.subSport : sportMesg?.subSport) ?? null;
  const sportSource = sessionSport != null ? "session" : "sport message";
  if (sport === "soccer") add("PASS", "sport", `sport = soccer (${sportSource})`);
  else if (sport === "training" && subSport === "cardioTraining") {
    add("PASS", "sport", `sport = training / cardioTraining (${sportSource})`);
  } else {
    add("FAIL", "sport", `sport = ${sport ?? "missing"} / ${subSport ?? "-"} (session: ${sessionSport ?? "-"} / ${session?.subSport ?? "-"}, `
      + `sport message: ${sportMesg?.sport ?? "-"} / ${sportMesg?.subSport ?? "-"}); want soccer or training / cardioTraining`);
  }
  // A distance lap is a native auto lap (Run profile), never written by the app.
  const distanceLaps = laps.map((l, i) => [i + 1, l.lapTrigger]).filter(([, t]) => t === "distance").map(([i]) => i);
  const triggers = [...new Set(laps.map((l) => l.lapTrigger ?? "-"))].join(", ");
  if (distanceLaps.length > 0) add("FAIL", "lap triggers", `lap(s) ${distanceLaps.join(", ")} have lapTrigger distance (native auto lap)`);
  else add("PASS", "lap triggers", `no distance laps (triggers: ${triggers || "none"})`);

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
    // With the time fields the timer runs through the Breaks, which have
    // records but no GPS, so the share counts only the Period windows
    // [lap start, lap start + playing_time + sideline_time].
    const windows = hasTimeFields
      ? laps.map((l, i) => {
        const from = ms(l.startTime);
        const len = (lapDev[i].playing_time ?? 0) + (lapDev[i].sideline_time ?? 0);
        return [from, from + len * 1000];
      })
      : null;
    const inWindow = (r) => windows.some(([a, b]) => ms(r.timestamp) >= a && ms(r.timestamp) <= b);
    const shareRecords = windows ? records.filter(inWindow) : records;
    const withPos = shareRecords.filter((r) => r.positionLat != null && r.positionLong != null).length;
    const share = shareRecords.length > 0 ? withPos / shareRecords.length : 0;
    const shareScope = windows ? ` of ${shareRecords.length} in the Period windows` : "";
    const detail = `${records.length} records, mean interval ${mean.toFixed(2)} s over ${n} gaps (${skipped} skipped at timer stops), ${(share * 100).toFixed(0)}%${shareScope} with position`;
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
  if (hasTimeFields) {
    // The Session timer runs kickoff to Summary: one start at kickoff, one per
    // Resume, each matched by a manual stop. An auto stop is Auto Pause.
    const autoStops = timerEvents.filter((e) => e.eventType !== "start" && e.timerTrigger === "auto").length;
    if (starts !== stops) add("FAIL", "timer events", `${starts} start, ${stops} stop; starts and stops must match`);
    if (autoStops > 0) add("FAIL", "timer events", `${autoStops} stop(s) with timerTrigger auto (Auto Pause)`);
    if (starts > 0) add("INFO", "timer events", `${starts} start (kickoff + ${starts - 1} Resume)`);
  } else if (stops > 0) {
    add("INFO", "timer events", `${stops} stop(s): End half, Breaks and pauses stop the timer in files from before this fix`);
  }

  // 4b. Time fields 10..13 (Playing Time and Sideline time).
  if (timeDescribed.length === 0) {
    add("INFO", "time fields", "no Playing Time fields (file from before this fix); Playing Time = timer time");
  } else if (!hasTimeFields) {
    add("FAIL", "time fields", `only ${timeDescribed.join(", ")} described; all four of ${TIME_FIELDS.join(", ")} or none`);
  } else {
    const tProbs = [];
    let lapPlay = 0, lapSide = 0;
    lapDev.forEach((d, i) => {
      const play = d.playing_time, side = d.sideline_time;
      if (!inRange(play, SCHEMA.playing_time)) tProbs.push(`lap ${i + 1} playing_time = ${play ?? "missing"}`);
      if (!inRange(side, SCHEMA.sideline_time)) tProbs.push(`lap ${i + 1} sideline_time = ${side ?? "missing"}`);
      if (Number.isInteger(play) && Number.isInteger(side)) {
        lapPlay += play; lapSide += side;
        const elapsed = Math.round(laps[i].totalElapsedTime ?? 0);
        if (play + side > elapsed + 1) tProbs.push(`lap ${i + 1} playing_time + sideline_time = ${play + side} s > elapsed ${elapsed} s + 1`);
      }
    });
    const tPlay = sessionDev.total_playing_time, tSide = sessionDev.total_sideline_time;
    if (!inRange(tPlay, SCHEMA.total_playing_time)) tProbs.push(`total_playing_time = ${tPlay ?? "missing"}`);
    if (!inRange(tSide, SCHEMA.total_sideline_time)) tProbs.push(`total_sideline_time = ${tSide ?? "missing"}`);
    if (Number.isInteger(tPlay) && Number.isInteger(tSide)) {
      // Each lap value is truncated, so the totals may exceed the lap sums by up to 1 s per lap.
      const tol = laps.length;
      if (Math.abs(tPlay - lapPlay) > tol) tProbs.push(`total_playing_time ${tPlay} s vs lap sum ${lapPlay} s (tolerance ${tol} s)`);
      if (Math.abs(tSide - lapSide) > tol) tProbs.push(`total_sideline_time ${tSide} s vs lap sum ${lapSide} s (tolerance ${tol} s)`);
      const timerTime = session?.totalTimerTime;
      if (!(Number.isFinite(timerTime) && timerTime >= tPlay + tSide - 1)) {
        tProbs.push(`session totalTimerTime ${timerTime ?? "missing"} s < total_playing_time + total_sideline_time ${tPlay + tSide} s - 1`);
      }
    }
    const tSummary = `laps ${lapDev.map((d) => `${d.playing_time}/${d.sideline_time}s`).join(", ")}; `
      + `session ${tPlay}/${tSide}s, timer ${session?.totalTimerTime ?? "-"} s`;
    if (tProbs.length === 0) add("PASS", "time fields", `playing_time/sideline_time: ${tSummary}`);
    else add("FAIL", "time fields", tProbs.join("; "));
  }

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
      if (!validEtLength(et, sessionDev.half_length)) {
        koProbs.push(`et_length = ${et ?? "null"} (want 0 or 1..${etLengthMax(sessionDev.half_length)}, at most half_length = ${sessionDev.half_length ?? "missing"})`);
      }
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
  playing_time: "uint16", sideline_time: "uint16", total_playing_time: "uint16", total_sideline_time: "uint16",
};
const SCHEMA_UNITS = {
  stoppage_time: "s", half_length: "min", et_length: "min",
  playing_time: "s", sideline_time: "s", total_playing_time: "s", total_sideline_time: "s",
};

// et: number of Extra Time halves played (laps 3, 4), or an array of lap
// periods to write after the regulation laps (e.g. [4] for laps 1, 2, 4).
// knockout: { etLength, pen: [h, a] | null, fields, numPeriods, penMissing } writes
// fields 7..9 like the watch does with Knockout At Kickoff on; pen null writes 255
// (Shootout not played). Without it they are absent. fields limits which knockout
// fields are described and written, numPeriods overrides num_periods, and
// penMissing describes the pen fields but writes no pen values.
//
// timeFields: true (all four) or a list of time field names writes fields
// 10..13 like the watch after the focus-loss fix, and runs the timer through
// the Breaks: one start at kickoff, one stop at the end, records (without GPS)
// in the Breaks, each lap closing at the next kickoff. Without it the file is
// one from before that fix (timer stopped in each Break, no time fields).
// sessionTimer overrides the session totalTimerTime. sport is [sport, subSport].
// distanceLap gives lap 1 lapTrigger distance. autoStop adds a 10 s Auto Pause
// (stop with timerTrigger auto, then a start) in the first half.
function encodeSynthetic({
  score = true, recordDevField = false, played = 2, et = 0, knockout = null,
  timeFields = false, sessionTimer = null, sport = ["soccer", "generic"], distanceLap = false, autoStop = false,
  halfLength = 45,
} = {}) {
  const devId = { developerDataIndex: 0, applicationId: Array(16).fill(0).map((_, i) => i + 1) };
  const koFields = knockout ? knockout.fields ?? KNOCKOUT_FIELDS : [];
  const tFields = timeFields === true ? TIME_FIELDS : timeFields || [];
  const throughBreaks = tFields.length > 0;
  const names = Object.keys(SCHEMA).filter((n) =>
    KNOCKOUT_FIELDS.includes(n) ? koFields.includes(n)
      : TIME_FIELDS.includes(n) ? tFields.includes(n)
        : score || !n.endsWith("_score"));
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
  // The last value is the Sideline time inside the half (time fields only).
  const etSlots = [[840, 990, 5, 0], [1050, 1200, 20, 10]];
  const etPeriods = Array.isArray(et) ? et : ET_PERIODS.slice(0, et);
  const halves = [[0, 300, 1, 12, 15], [420, 720, 2, 45, 0]].slice(0, played)
    .concat(etPeriods.map((p, i) => [etSlots[i][0], etSlots[i][1], p, etSlots[i][2], etSlots[i][3]]));
  const end = halves[halves.length - 1][1];
  const autoPause = autoStop ? [100, 110] : null;
  const pauseLen = autoPause ? autoPause[1] - autoPause[0] : 0;
  const timer = (throughBreaks ? end : halves.reduce((t, [from, to]) => t + to - from, 0)) - pauseLen;
  // timerTrigger is a subfield of event.data (0 manual, 1 auto); the encoder takes data only.
  const timerEvent = (s, eventType, auto = false) =>
    write(Profile.MesgNum.EVENT, { timestamp: at(s), event: "timer", eventType, data: auto ? 1 : 0 });
  const record = (s, period, gps) => {
    const rec = { timestamp: at(s), heartRate: 150 };
    if (gps) Object.assign(rec, { positionLat: 495000000 + s, positionLong: -1500000 + s });
    if (recordDevField) rec.developerFields = { period };
    write(Profile.MesgNum.RECORD, rec);
  };
  let totalPlay = 0, totalSide = 0;
  halves.forEach(([from, to, period, stoppage, side], i) => {
    // With the time fields the lap runs to the next kickoff (or the end) and covers the Break.
    const lapEnd = throughBreaks && i + 1 < halves.length ? halves[i + 1][0] : to;
    if (!throughBreaks || i === 0) timerEvent(from, "start");
    for (let s = from; s < lapEnd; s++) {
      if (autoPause && s === autoPause[0]) timerEvent(s, "stopAll", true);
      if (autoPause && s === autoPause[1]) timerEvent(s, "start");
      record(s, period, s < to);
    }
    if (!throughBreaks || i + 1 === halves.length) timerEvent(lapEnd, "stopAll");
    const lapDevFields = { period, stoppage_time: stoppage };
    const play = to - from - side;
    if (tFields.includes("playing_time")) lapDevFields.playing_time = play;
    if (tFields.includes("sideline_time")) lapDevFields.sideline_time = side;
    totalPlay += play; totalSide += side;
    const lapTimer = lapEnd - from - (i === 0 ? pauseLen : 0);
    const lap = {
      timestamp: at(lapEnd), startTime: at(from), totalElapsedTime: lapEnd - from, totalTimerTime: lapTimer,
      sport: sport[0], developerFields: lapDevFields,
    };
    if (distanceLap && i === 0) lap.lapTrigger = "distance";
    write(Profile.MesgNum.LAP, lap);
  });

  const sessionDev = { half_length: halfLength, num_periods: 2, position: 3 };
  if (score) Object.assign(sessionDev, { home_score: 2, away_score: 1 });
  if (tFields.includes("total_playing_time")) sessionDev.total_playing_time = totalPlay;
  if (tFields.includes("total_sideline_time")) sessionDev.total_sideline_time = totalSide;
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
    timestamp: at(end), startTime: start, totalElapsedTime: end, totalTimerTime: sessionTimer ?? timer,
    sport: sport[0], subSport: sport[1], numLaps: halves.length, firstLapIndex: 0, developerFields: sessionDev,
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
    { title: "et_length 61", file: { et: 2, knockout: { etLength: 61, pen: null } }, opts: {}, expectFail: ["knockout fields"] },
    // ET Length is 1..Half Length.
    { title: "et_length 2 with half_length 2", file: { et: 2, halfLength: 2, knockout: { etLength: 2, pen: null } },
      opts: {}, expectFail: [] },
    { title: "et_length 1 with half_length 45", file: { et: 2, knockout: { etLength: 1, pen: null } }, opts: {}, expectFail: [] },
    { title: "et_length 5 with half_length 45", file: { et: 2, knockout: { etLength: 5, pen: null } }, opts: {}, expectFail: [] },
    { title: "et_length 30 with half_length 45", file: { et: 2, knockout: { etLength: 30, pen: null } }, opts: {}, expectFail: [] },
    { title: "et_length 45 with half_length 45", file: { et: 2, knockout: { etLength: 45, pen: null } }, opts: {}, expectFail: [] },
    { title: "et_length 46 above half_length 45", file: { et: 2, knockout: { etLength: 46, pen: null } },
      opts: {}, expectFail: ["knockout fields"] },
    { title: "et_length 3 above half_length 2", file: { et: 2, halfLength: 2, knockout: { etLength: 3, pen: null } },
      opts: {}, expectFail: ["knockout fields"] },
    { title: "laps 1, 2, 4", file: { et: [4], knockout: { etLength: 15, pen: null } }, opts: {}, expectFail: ["laps"] },
    { title: "et_length 15 with no Extra Time laps", file: { knockout: { etLength: 15, pen: null } }, opts: {}, expectFail: ["knockout fields"] },
    { title: "knockout fields with num_periods 4", file: { knockout: { etLength: 0, pen: null, numPeriods: 4 } },
      opts: {}, expectFail: ["knockout fields"] },
    // Playing Time and Sideline time fields, timer kickoff to Summary (Req 2.14, 2.15, 3.5).
    { title: "time fields, timer through the break", file: { timeFields: true }, opts: {}, expectFail: [],
      expectInfo: "1 start (kickoff + 0 Resume)", expectReason: ["time fields", "playing_time/sideline_time"] },
    { title: "time fields, Extra Time (positions over the Period windows)",
      file: { timeFields: true, et: 2, knockout: { etLength: 15, pen: [4, 3] } }, opts: {}, expectFail: [],
      expectReason: ["records", "in the Period windows"] },
    { title: "file from before the fix", file: {}, opts: {}, expectFail: [], expectInfo: "no Playing Time fields" },
    { title: "three of four time fields",
      file: { timeFields: ["playing_time", "sideline_time", "total_playing_time"] }, opts: {}, expectFail: ["time fields"] },
    { title: "session totalTimerTime below Playing + Sideline", file: { timeFields: true, sessionTimer: 500 },
      opts: {}, expectFail: ["time fields"] },
    { title: "Cardio sport", file: { timeFields: true, sport: ["training", "cardioTraining"] }, opts: {}, expectFail: [],
      expectReason: ["sport", "training / cardioTraining"] },
    { title: "running sport", file: { timeFields: true, sport: ["running", "generic"] }, opts: {}, expectFail: ["sport"] },
    { title: "distance lap", file: { timeFields: true, distanceLap: true }, opts: {}, expectFail: ["lap triggers"] },
    { title: "auto timer stop", file: { timeFields: true, autoStop: true }, opts: {}, expectFail: ["timer events"],
      expectInfo: "2 start (kickoff + 1 Resume)" },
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
