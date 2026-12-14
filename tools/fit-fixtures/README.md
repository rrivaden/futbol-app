# fit-fixtures

Builds the synthetic FIT_Import fixtures in `shared/fixtures/fit/` (task 6.20, design "Garmin FIT import", Requirements 21.3, 21.4, 21.7, 21.8). It uses `@garmin/fitsdk` 21.218.0, the same pinned version as `tools/fit-check`.

## Regenerate

```sh
cd tools/fit-fixtures
npm ci
npm run gen            # writes ../../shared/fixtures/fit/
node gen.mjs --out DIR # writes somewhere else, for example to compare runs
npm run self-test      # node gen.mjs --self-test (also run in CI)
```
The self-test builds the files twice in memory and checks that the builds are byte-identical, that they equal the committed files in `shared/fixtures/fit/`, that `not-futbol.fit` decodes with no errors as one soccer session with 601 records and no developer data, and that `corrupt-crc.fit` and `truncated.fit` fail the SDK integrity check. It writes nothing.

The data is fixed, so two runs give byte-identical files. Commit the regenerated files only after a deliberate change to `gen.mjs` or an SDK version bump.

## Files

| File | Content | Expected import result |
|---|---|---|
| `not-futbol.fit` | A valid 10 min soccer activity (`file_id` type activity, manufacturer `development`, 601 records at 1 Hz on a 40 m circle at 10 N, 30 W, one lap, one session), with no `developer_data_id` and no field descriptions, as a native watch profile records it | "Not a Futbol activity" (the sport alone does not make a Futbol activity) |
| `corrupt-crc.fit` | `not-futbol.fit` with the 2-byte file CRC inverted; header and data are intact | "Import failed" (integrity check) |
| `truncated.fit` | The first half of `not-futbol.fit`; the header still gives the full data size | "Import failed" (integrity and decode error) |

`tools/fit-check` output on these files (exit 1 for all three, since none is a Futbol file):

- `not-futbol.fit`: `PASS file: header, size and CRC are valid`, `PASS field ids: 0 field description(s)`; the Futbol field checks (laps, lap fields, session fields) fail.
- `corrupt-crc.fit`: `FAIL file: integrity=false, 1 decode error(s): Error: FIT Runtime Error at byte 13535 CRC error`.
- `truncated.fit`: `FAIL file: integrity=false, 1 decode error(s): Error: FIT Runtime Error end of stream at byte 6764`.

The recorded Garmin_App fixtures (`regulation-score.fit`, `score-off.fit`, `knockout-et-shootout.fit` and their `.expected.json`) are not built here: they come from the Connect IQ simulator on the Mac.
