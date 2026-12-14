#!/usr/bin/env node
// FIT fixtures (task 6.20, Requirements 21.3, 21.4, 21.7, 21.8): builds the
// FIT_Import fixtures that are not recorded with the Garmin_App.
//
//   node tools/fit-fixtures/gen.mjs [--patch | --synthetic] [--out DIR]
//   node tools/fit-fixtures/gen.mjs --self-test
//
// Writes to DIR (default shared/fixtures/fit/), all files unless --patch or --synthetic:
//   not-futbol.fit    (synthetic) a valid soccer activity with no developer data, as a
//                     native watch profile would record it ("Not a Futbol activity")
//   corrupt-crc.fit   (synthetic) not-futbol.fit with the file CRC (last 2 bytes) inverted
//   truncated.fit     (synthetic) the first half of not-futbol.fit (header still gives the full size)
//   regulation-score.fit, score-off.fit, knockout-et-shootout.fit
//                     (patch) the Connect IQ simulator recordings in shared/fixtures/fit/raw/
//                     <name>.sim.fit with developer_data_id.application_id set to the manifest
//                     id and file_id.serial_number set to SERIAL, in place, CRCs recomputed
//
// The inputs are fixed, so every run gives byte-identical files.

import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { Decoder, Encoder, Profile, Stream } from "@garmin/fitsdk";

const HERE = dirname(fileURLToPath(import.meta.url));
const DEFAULT_OUT = resolve(HERE, "../../shared/fixtures/fit");

// Open Atlantic Ocean at 10 N, 30 W, like shared/fixtures/routes/pitch-loop.gpx.
const CENTRE_LAT = 10.0;
const CENTRE_LON = -30.0;
const START = new Date("2025-01-01T10:00:00Z");
const DURATION_S = 600;
const LOOP_S = 60; // one 60 s lap of a 40 m radius circle, about 4.2 m/s
const RADIUS_M = 40;
const M_PER_DEG_LAT = 111320;

const semicircles = (deg) => Math.round((deg * 2 ** 31) / 180);
const at = (s) => new Date(START.getTime() + s * 1000);

function notFutbol() {
  const encoder = new Encoder();
  const write = (mesgNum, mesg) => encoder.onMesg(mesgNum, mesg);
  const speed = (2 * Math.PI * RADIUS_M) / LOOP_S;
  const mPerDegLon = M_PER_DEG_LAT * Math.cos((CENTRE_LAT * Math.PI) / 180);

  write(Profile.MesgNum.FILE_ID, {
    type: "activity", manufacturer: "development", product: 1, serialNumber: 1234567890, timeCreated: START,
  });
  write(Profile.MesgNum.EVENT, { timestamp: at(0), event: "timer", eventType: "start", data: 0 });
  let maxHr = 0, hrSum = 0, distance = 0;
  for (let s = 0; s <= DURATION_S; s++) {
    const a = (2 * Math.PI * s) / LOOP_S;
    const lat = CENTRE_LAT + (RADIUS_M * Math.sin(a)) / M_PER_DEG_LAT;
    const lon = CENTRE_LON + (RADIUS_M * Math.cos(a)) / mPerDegLon;
    // HR rises from 100 to 160 over the first 5 minutes, then holds with a small wobble.
    const hr = Math.min(160, 100 + Math.floor(s / 5)) + (s % 7) - 3;
    if (s > 0) distance += speed;
    maxHr = Math.max(maxHr, hr); hrSum += hr;
    write(Profile.MesgNum.RECORD, {
      timestamp: at(s), positionLat: semicircles(lat), positionLong: semicircles(lon),
      heartRate: hr, distance: Math.round(distance * 100) / 100, enhancedSpeed: Math.round(speed * 1000) / 1000,
    });
  }
  write(Profile.MesgNum.EVENT, { timestamp: at(DURATION_S), event: "timer", eventType: "stopAll", data: 0 });
  const totals = {
    startTime: START, totalElapsedTime: DURATION_S, totalTimerTime: DURATION_S,
    totalDistance: Math.round(distance * 100) / 100, totalCalories: 120,
    avgHeartRate: Math.round(hrSum / (DURATION_S + 1)), maxHeartRate: maxHr,
    enhancedAvgSpeed: Math.round(speed * 1000) / 1000, enhancedMaxSpeed: Math.round(speed * 1000) / 1000,
    sport: "soccer", subSport: "generic",
  };
  write(Profile.MesgNum.LAP, { timestamp: at(DURATION_S), ...totals, lapTrigger: "sessionEnd" });
  write(Profile.MesgNum.SESSION, { timestamp: at(DURATION_S), ...totals, numLaps: 1, firstLapIndex: 0 });
  write(Profile.MesgNum.ACTIVITY, {
    timestamp: at(DURATION_S), totalTimerTime: DURATION_S, numSessions: 1, type: "manual",
  });
  return Buffer.from(encoder.close());
}

// Inverts the 2-byte file CRC at the end; header and data stay intact.
function corruptCrc(fit) {
  const out = Buffer.from(fit);
  out[out.length - 2] ^= 0xff;
  out[out.length - 1] ^= 0xff;
  return out;
}

// Keeps the first half; the header's data size still names the full file.
const truncated = (fit) => Buffer.from(fit.subarray(0, Math.floor(fit.length / 2)));

function synthetic() {
  const base = notFutbol();
  return { "not-futbol.fit": base, "corrupt-crc.fit": corruptCrc(base), "truncated.fit": truncated(base) };
}
// ---- Patch mode (recorded fixtures) ----------------------------------------------------------
// The Connect IQ simulator (vivoactive3m) leaves three things a real watch fills in:
//   developer_data_id.application_id  16 zero bytes  -> the Garmin_App manifest id APP_ID
//   file_id.serial_number             0 (uint32z invalid, "absent") -> SERIAL
//   session/lap avg_heart_rate and max_heart_rate  1 bpm (simulator placeholder, outside the
//                                     Match_Record range 20..250) -> 0xFF, the uint8 invalid
//                                     value, i.e. "no HR data", as a watch without HR writes it
// The patch overwrites exactly those bytes in place, found from the definition messages (no
// re-encode, no size change), then recomputes the header CRC (a 14-byte header with a non-zero
// CRC) and the file CRC.
export const RAW_DIR = join(DEFAULT_OUT, "raw");
export const RECORDED = ["regulation-score", "score-off", "knockout-et-shootout"];
// garmin/manifest.xml application id, as 16 bytes in UUID string order (FitDecoder reads them so).
export const APP_ID = "d5ab6c61-a7c3-46f6-9dad-a1ecb885baae";
// A fixed made-up serial, so file_id gives a stable fitActivityId (manufacturer-product-serial-time).
export const SERIAL = 3456789012;
const APP_ID_BYTES = Buffer.from(APP_ID.replace(/-/g, ""), "hex");
// Patched fields: "<global mesg>:<field>" -> { name, size, write(buf, offset, bigEndian) }.
const HR_ABSENT = { size: 1, write: (b, o) => { b[o] = 0xff; } };
export const PATCH_FIELDS = {
  "0:3": { name: "file_id.serial_number", size: 4, write: (b, o, be) => (be ? b.writeUInt32BE(SERIAL, o) : b.writeUInt32LE(SERIAL, o)) },
  "207:1": { name: "developer_data_id.application_id", size: 16, write: (b, o) => APP_ID_BYTES.copy(b, o) },
  "18:16": { name: "session.avg_heart_rate", ...HR_ABSENT },
  "18:17": { name: "session.max_heart_rate", ...HR_ABSENT },
  "19:15": { name: "lap.avg_heart_rate", ...HR_ABSENT },
  "19:16": { name: "lap.max_heart_rate", ...HR_ABSENT },
};
const CRC_TABLE = [0x0000, 0xcc01, 0xd801, 0x1400, 0xf001, 0x3c00, 0x2800, 0xe401,
  0xa001, 0x6c00, 0x7800, 0xb401, 0x5000, 0x9c01, 0x8801, 0x4400];
export function fitCrc(bytes, from = 0, to = bytes.length) {
  let crc = 0;
  for (let i = from; i < to; i++) {
    const b = bytes[i];
    let t = CRC_TABLE[crc & 0xf]; crc = (crc >> 4) & 0x0fff; crc = crc ^ t ^ CRC_TABLE[b & 0xf];
    t = CRC_TABLE[crc & 0xf]; crc = (crc >> 4) & 0x0fff; crc = crc ^ t ^ CRC_TABLE[(b >> 4) & 0xf];
  }
  return crc;
}
// Walks the data records and returns the byte ranges of the fields to patch:
// [{ offset, size, key, arch }], one per data message that carries a PATCH_FIELDS field.
export function patchTargets(b) {
  const hs = b[0];
  const end = hs + b.readUInt32LE(4);
  if (end + 2 !== b.length) throw new Error(`header data size ${end - hs} does not match file length ${b.length}`);
  const defs = new Map();
  const out = [];
  let p = hs;
  while (p < end) {
    const h = b[p];
    if (h & 0x80) { // compressed-timestamp data message
      const d = defs.get((h >> 5) & 3);
      if (!d) throw new Error(`data message at ${p} with no definition`);
      p += 1 + d.size;
      continue;
    }
    const local = h & 0x0f;
    if (h & 0x40) { // definition message
      const arch = b[p + 2];
      const global = arch ? b.readUInt16BE(p + 3) : b.readUInt16LE(p + 3);
      let q = p + 6, size = 0;
      const fields = [];
      for (let i = 0; i < b[p + 5]; i++, q += 3) { fields.push({ num: b[q], size: b[q + 1], at: size }); size += b[q + 1]; }
      if (h & 0x20) { const n = b[q++]; for (let i = 0; i < n; i++, q += 3) size += b[q + 1]; }
      defs.set(local, { global, arch, fields, size });
      p = q;
    } else {
      const d = defs.get(local);
      if (!d) throw new Error(`data message at ${p} with no definition`);
      for (const f of d.fields) {
        const key = `${d.global}:${f.num}`;
        if (PATCH_FIELDS[key]) out.push({ offset: p + 1 + f.at, size: f.size, key, arch: d.arch });
      }
      p += 1 + d.size;
    }
  }
  if (p !== end) throw new Error(`records end at ${p}, header says ${end}`);
  return out;
}
export function patch(raw) {
  const out = Buffer.from(raw);
  const targets = patchTargets(out);
  for (const key of ["0:3", "207:1"]) {
    if (!targets.some((t) => t.key === key)) throw new Error(`no ${PATCH_FIELDS[key].name} field`);
  }
  for (const t of targets) {
    const f = PATCH_FIELDS[t.key];
    if (t.size !== f.size) throw new Error(`${f.name} is ${t.size} bytes, expected ${f.size}`);
    f.write(out, t.offset, t.arch === 1);
  }
  if (out[0] === 14 && out.readUInt16LE(12) !== 0) out.writeUInt16LE(fitCrc(out, 0, 12), 12);
  out.writeUInt16LE(fitCrc(out, 0, out.length - 2), out.length - 2);
  return { bytes: out, targets };
}
function recorded() {
  const files = {};
  for (const name of RECORDED) files[`${name}.fit`] = patch(readFileSync(join(RAW_DIR, `${name}.sim.fit`))).bytes;
  return files;
}
function build() {
  return { ...synthetic(), ...recorded() };
}

function decode(bytes) {
  const decoder = new Decoder(Stream.fromBuffer(bytes));
  const isFit = decoder.isFIT();
  const integrity = decoder.checkIntegrity();
  // A fresh decoder: checkIntegrity reads the stream to its end.
  const { messages, errors } = new Decoder(Stream.fromBuffer(bytes)).read();
  return { isFit, integrity, messages, errors };
}

// --self-test (also checks the patched recordings, see the README): two builds are byte-identical, the committed files in
// shared/fixtures/fit/ equal the build, not-futbol.fit decodes cleanly as a
// soccer activity with no developer data, and the other two fail integrity.
// Prints one PASS/FAIL line per check; exit 0 only if all pass.
function selfTest() {
  let failed = 0;
  const check = (ok, what) => {
    console.log(`${ok ? "PASS" : "FAIL"} ${what}`);
    if (!ok) failed++;
  };
  const a = build();
  const b = build();
  for (const name of Object.keys(a)) {
    check(a[name].equals(b[name]), `${name}: two builds are byte-identical (${a[name].length} bytes)`);
    const committed = join(DEFAULT_OUT, name);
    check(existsSync(committed) && readFileSync(committed).equals(a[name]),
      `${name}: equals the committed shared/fixtures/fit/${name}`);
  }
  const nf = decode(a["not-futbol.fit"]);
  check(nf.isFit && nf.integrity && nf.errors.length === 0, "not-futbol.fit: valid FIT, CRC ok, no decode errors");
  check(nf.messages.sessionMesgs?.length === 1 && nf.messages.sessionMesgs[0].sport === "soccer",
    "not-futbol.fit: one soccer session");
  check(nf.messages.recordMesgs?.length === DURATION_S + 1, `not-futbol.fit: ${DURATION_S + 1} records`);
  check(!nf.messages.developerDataIdMesgs?.length && !nf.messages.fieldDescriptionMesgs?.length,
    "not-futbol.fit: no developer_data_id and no field descriptions");
  for (const name of ["corrupt-crc.fit", "truncated.fit"]) {
    const d = decode(a[name]);
    check(d.isFit && !d.integrity, `${name}: FIT header, integrity check fails`);
  }
  // Recorded fixtures: the patched file decodes cleanly with the manifest id and the serial, and
  // differs from the raw recording only in the patched field bytes and the CRCs.
  const appIdBytes = [...Buffer.from(APP_ID.replace(/-/g, ""), "hex")];
  const PATCHED_KEYS = new Set(["serialNumber", "applicationId", "avgHeartRate", "maxHeartRate"]);
  const strip = (m) => JSON.stringify(m, (k, v) => (PATCHED_KEYS.has(k) ? undefined : v));
  for (const base of RECORDED) {
    const name = `${base}.fit`;
    const raw = readFileSync(join(RAW_DIR, `${base}.sim.fit`));
    const { bytes, targets } = patch(raw);
    const d = decode(bytes);
    check(d.isFit && d.integrity && d.errors.length === 0, `${name}: valid FIT, CRC ok, no decode errors`);
    const fid = d.messages.fileIdMesgs ?? [];
    const dev = d.messages.developerDataIdMesgs ?? [];
    check(fid.length === 1 && fid[0].serialNumber === SERIAL, `${name}: file_id.serial_number = ${SERIAL}`);
    check(dev.length === 1 && JSON.stringify(dev[0].applicationId) === JSON.stringify(appIdBytes),
      `${name}: developer_data_id.application_id = ${APP_ID}`);
    const count = (key) => targets.filter((t) => t.key === key).length;
    const laps = d.messages.lapMesgs ?? [], sessions = d.messages.sessionMesgs ?? [];
    check(count("0:3") === 1 && count("207:1") === 1 && count("18:16") === sessions.length && count("18:17") === sessions.length &&
      count("19:15") === laps.length && count("19:16") === laps.length,
      `${name}: patched ${targets.length} field(s): serial_number, application_id, avg/max HR of ${sessions.length} session(s) and ${laps.length} lap(s)`);
    check([...sessions, ...laps].every((x) => x.avgHeartRate == null && x.maxHeartRate == null),
      `${name}: session and lap avg/max heart rate absent`);
    const allowed = new Set([12, 13, bytes.length - 2, bytes.length - 1]);
    for (const t of targets) for (let i = 0; i < t.size; i++) allowed.add(t.offset + i);
    const changed = [];
    for (let i = 0; i < raw.length; i++) if (raw[i] !== bytes[i]) changed.push(i);
    check(raw.length === bytes.length && changed.every((i) => allowed.has(i)),
      `${name}: same length as raw, ${changed.length} byte(s) differ, all in the patched fields or CRCs`);
    const r = decode(raw);
    check(strip(r.messages) === strip(d.messages), `${name}: every other decoded value equals the raw recording`);
  }
  console.log(failed === 0 ? "self-test: all checks pass" : `self-test: ${failed} check(s) failed`);
  return failed === 0 ? 0 : 1;
}

function main(argv) {
  let out = DEFAULT_OUT;
  let only = null;
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--out" && argv[i + 1]) out = resolve(argv[++i]);
    else if (argv[i] === "--patch") only = "patch";
    else if (argv[i] === "--synthetic") only = "synthetic";
    else if (argv[i] === "--self-test" && argv.length === 1) return selfTest();
    else {
      console.error("Usage: node tools/fit-fixtures/gen.mjs [--patch | --synthetic] [--out DIR] | --self-test");
      return 2;
    }
  }
  mkdirSync(out, { recursive: true });
  const files = only === "patch" ? recorded() : only === "synthetic" ? synthetic() : build();
  for (const [name, bytes] of Object.entries(files)) {
    writeFileSync(join(out, name), bytes);
    console.log(`wrote ${join(out, name)} (${bytes.length} bytes)`);
  }
  return 0;
}

process.exitCode = main(process.argv.slice(2));
