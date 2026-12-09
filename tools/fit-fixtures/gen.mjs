#!/usr/bin/env node
// FIT fixtures (task 6.20, Requirements 21.3, 21.4, 21.7, 21.8): builds the
// FIT_Import fixtures that are not recorded with the Garmin_App.
//
//   node tools/fit-fixtures/gen.mjs [--out DIR]
//
// Writes to DIR (default shared/fixtures/fit/):
//   not-futbol.fit    a valid soccer activity with no developer data, as a
//                     native watch profile would record it ("Not a Futbol activity")
//   corrupt-crc.fit   not-futbol.fit with the file CRC (last 2 bytes) inverted
//   truncated.fit     the first half of not-futbol.fit (header still gives the full size)
//
// All data is synthetic and fixed, so every run gives byte-identical files.

import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { Encoder, Profile } from "@garmin/fitsdk";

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

function main(argv) {
  let out = DEFAULT_OUT;
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--out" && argv[i + 1]) out = resolve(argv[++i]);
    else {
      console.error("Usage: node tools/fit-fixtures/gen.mjs [--out DIR]");
      return 2;
    }
  }
  mkdirSync(out, { recursive: true });
  const base = notFutbol();
  const files = { "not-futbol.fit": base, "corrupt-crc.fit": corruptCrc(base), "truncated.fit": truncated(base) };
  for (const [name, bytes] of Object.entries(files)) {
    writeFileSync(join(out, name), bytes);
    console.log(`wrote ${join(out, name)} (${bytes.length} bytes)`);
  }
  return 0;
}

process.exitCode = main(process.argv.slice(2));
