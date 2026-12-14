#!/usr/bin/env node
// FIT fixtures (task 6.20, Requirements 21.3, 21.4, 21.7, 21.8): builds the
// FIT_Import fixtures that are not recorded with the Garmin_App.
//
//   node tools/fit-fixtures/gen.mjs [--out DIR]
//   node tools/fit-fixtures/gen.mjs --self-test
//
// Writes to DIR (default shared/fixtures/fit/):
//   not-futbol.fit    a valid soccer activity with no developer data, as a
//                     native watch profile would record it ("Not a Futbol activity")
//   corrupt-crc.fit   not-futbol.fit with the file CRC (last 2 bytes) inverted
//   truncated.fit     the first half of not-futbol.fit (header still gives the full size)
//
// All data is synthetic and fixed, so every run gives byte-identical files.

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

function build() {
  const base = notFutbol();
  return { "not-futbol.fit": base, "corrupt-crc.fit": corruptCrc(base), "truncated.fit": truncated(base) };
}

function decode(bytes) {
  const decoder = new Decoder(Stream.fromBuffer(bytes));
  const isFit = decoder.isFIT();
  const integrity = decoder.checkIntegrity();
  // A fresh decoder: checkIntegrity reads the stream to its end.
  const { messages, errors } = new Decoder(Stream.fromBuffer(bytes)).read();
  return { isFit, integrity, messages, errors };
}

// --self-test: two builds are byte-identical, the committed files in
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
  console.log(failed === 0 ? "self-test: all checks pass" : `self-test: ${failed} check(s) failed`);
  return failed === 0 ? 0 : 1;
}

function main(argv) {
  let out = DEFAULT_OUT;
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--out" && argv[i + 1]) out = resolve(argv[++i]);
    else if (argv[i] === "--self-test" && argv.length === 1) return selfTest();
    else {
      console.error("Usage: node tools/fit-fixtures/gen.mjs [--out DIR] | --self-test");
      return 2;
    }
  }
  mkdirSync(out, { recursive: true });
  const files = build();
  for (const [name, bytes] of Object.entries(files)) {
    writeFileSync(join(out, name), bytes);
    console.log(`wrote ${join(out, name)} (${bytes.length} bytes)`);
  }
  return 0;
}

process.exitCode = main(process.argv.slice(2));
