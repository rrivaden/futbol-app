# fit-fixtures

Builds the FIT_Import fixtures in `shared/fixtures/fit/`: the synthetic negatives, and the patched Connect IQ simulator recordings (task 6.20, design "Garmin FIT import", Requirements 21.3, 21.4, 21.7, 21.8). It uses `@garmin/fitsdk` 21.218.0, the same pinned version as `tools/fit-check`.

## Regenerate

```sh
cd tools/fit-fixtures
npm ci
npm run gen            # writes all six files to ../../shared/fixtures/fit/
node gen.mjs --synthetic   # only not-futbol.fit, corrupt-crc.fit, truncated.fit
node gen.mjs --patch       # only the three recorded fixtures, from ../../shared/fixtures/fit/raw/<name>.sim.fit
node gen.mjs --out DIR # writes somewhere else, for example to compare runs
npm run self-test      # node gen.mjs --self-test (also run in CI)
```
The self-test builds the files twice in memory and checks that the builds are byte-identical, that they equal the committed files in `shared/fixtures/fit/`, that `not-futbol.fit` decodes with no errors as one soccer session with 601 records and no developer data, and that `corrupt-crc.fit` and `truncated.fit` fail the SDK integrity check. For each recorded fixture it checks that the patched file decodes with a valid CRC and no errors, carries the manifest id and the serial, has no session or lap average and maximum HR, has the same length as the raw recording with every differing byte inside a patched field or a CRC, and decodes to the same values as the raw file apart from the patched fields. It writes nothing.

The inputs are fixed, so two runs give byte-identical files. Commit the regenerated files only after a deliberate change to `gen.mjs` or an SDK version bump.
## Patch mode
The Connect IQ simulator leaves device fields that a real watch fills in. `--patch` walks the records of `raw/<name>.sim.fit`, finds each field's byte offset from its definition message (local message types, architecture, field sizes; no re-encode), overwrites it in every data message that carries it, recomputes the header CRC (14-byte header with a non-zero CRC; the header itself does not change) and the file CRC, and writes `<name>.fit` with the same length:
| Field | Patched value |
|---|---|
| `developer_data_id.application_id` (mesg 207, field 1, 16 bytes) | `d5ab6c61-a7c3-46f6-9dad-a1ecb885baae` from `garmin/manifest.xml`, bytes in UUID string order (raw: 16 zero bytes) |
| `file_id.serial_number` (mesg 0, field 3, uint32z) | 3456789012, fixed and made up (raw: 0, absent) |
| `session.avg_heart_rate`, `max_heart_rate` (mesg 18, fields 16, 17) and `lap.avg_heart_rate`, `max_heart_rate` (mesg 19, fields 15, 16) | 0xFF, absent (raw: 1 bpm, a simulator placeholder that fails the Match_Record range 20..250) |
Provenance of the recordings and the reasons for each value: `shared/fixtures/README.md`, "fit/".

## Files

| File | Content | Expected import result |
|---|---|---|
| `not-futbol.fit` | A valid 10 min soccer activity (`file_id` type activity, manufacturer `development`, 601 records at 1 Hz on a 40 m circle at 10 N, 30 W, one lap, one session), with no `developer_data_id` and no field descriptions, as a native watch profile records it | "Not a Futbol activity" (the sport alone does not make a Futbol activity) |
| `corrupt-crc.fit` | `not-futbol.fit` with the 2-byte file CRC inverted; header and data are intact | "Import failed" (integrity check) |
| `truncated.fit` | The first half of `not-futbol.fit`; the header still gives the full data size | "Import failed" (integrity and decode error) |
| `regulation-score.fit`, `score-off.fit`, `knockout-et-shootout.fit` | `raw/<name>.sim.fit` patched as above | Imported; must equal `<name>.expected.json` apart from `id` |

`tools/fit-check` output on the synthetic files (exit 1 for all three, since none is a Futbol file):

- `not-futbol.fit`: `PASS file: header, size and CRC are valid`, `PASS field ids: 0 field description(s)`; the Futbol field checks (laps, lap fields, session fields) fail.
- `corrupt-crc.fit`: `FAIL file: integrity=false, 1 decode error(s): Error: FIT Runtime Error at byte 13535 CRC error`.
- `truncated.fit`: `FAIL file: integrity=false, 1 decode error(s): Error: FIT Runtime Error end of stream at byte 6764`.


`tools/fit-check` on the patched files (`--score on`, `off`, `on`): every check passes except `records` (3, 3 and 5 records, no position: the simulator ran without sensor data); `knockout-et-shootout.fit` shows Extra Time laps [3,4], `pen_home=3`, `pen_away=1`, score 2-2. The `.expected.json` files are written by hand from the design mapping table, not by this tool.
