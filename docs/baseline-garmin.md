# Garmin baseline before the garmin/ move

Recorded for the multi-platform-watch-apps spec, task 1.1 (Requirement 12.4).
Task 1.2 moves the Garmin app into `garmin/`; after the move these numbers
should match: same test totals and the same `.prg` sizes.

- Date: 2026-12-06 (02:50 UTC)
- Commit: `183530c` (main; the fix for the parse error from `9cde260` is the
  only change since `2683bb1`)
- SDK: Connect IQ 9.3.0 (`connectiq-sdk-lin-9.3.0-2026-10-20-95888f262`),
  device `vivoactive3m`, typecheck level 2
- Host: Linux, simulator in Docker (`futbol-ciq-sim:9.3.0`)

## Commands

```
scripts/build.sh release
scripts/build.sh tour
scripts/build.sh run-tests-batched      # TEST_BATCH_SIZE=15 (default)
```

All three exited 0.

## Test totals

| Batch | Passed | Failed | Errors | Skipped |
|---|---|---|---|---|
| 1 | 76 | 0 | 0 | 0 |
| 2 | 68 | 0 | 0 | 0 |
| 3 | 75 | 0 | 0 | 0 |
| 4 | 82 | 0 | 0 | 0 |
| 5 | 50 | 0 | 0 | 0 |
| **Total** | **351** | **0** | **0** | **0** |

- Test files: 72 in `test/` (70 with tests, plus the helpers `Fakes.mc` and
  `Prng.mc`, which go into every batch).
- Test count: 351 `(:test)` functions in `test/`; all 351 ran.
- Batches: 5 (15, 15, 15, 15 and 10 test files).
- Time: 200 s wall clock for `run-tests-batched` (build plus five
  containers); `release` and `tour` took about 5 s each.

## Build sizes

| File | Bytes | % of budget (786432) | sha256 |
|---|---|---|---|
| `bin/futbol.prg` | 266748 | 33% | `0646d19ee0fc4d5765e0700f8891716e964dfc1ecf3cf66ab42d578b0bb029bd` |
| `bin/futbol-tour.prg` | 281772 | 35% | `e60fdc2421166d7823120f310f8a13ca4983d1945992e09ce2e9e4d6151f93dc` |
| `bin/futbol-test-batch1.prg` | 385548 | 49% | |
| `bin/futbol-test-batch2.prg` | 449436 | 57% | |
| `bin/futbol-test-batch3.prg` | 471052 | 59% | |
| `bin/futbol-test-batch4.prg` | 392028 | 49% | |
| `bin/futbol-test-batch5.prg` | 342748 | 43% | |

The budget is 75% of the vivoactive3m watchApp `memoryLimit` (1048576).
The sha256 values may change after the move if the compiler embeds paths;
the byte sizes are the comparison that matters.

After the move (commit `c229ce6`) the sizes are 267020 bytes for
`bin/futbol.prg` and 282060 bytes for `bin/futbol-tour.prg`, 272 and 288
bytes more than above. The only cause is that the compiler embeds absolute
source paths, which are 7 characters longer with `garmin/`. The test files
are now in `garmin/test/`. Task 1.4 passes with the same test totals as
above, 0 warnings, and `.prg` sizes equal to these post-move values.

## Warnings

0 compiler warnings in the `release`, `tour` and all five batch builds.

## Logs

Logs are under `bin/`, which git ignores; they are not committed.

- `bin/baseline/release.log`, `bin/baseline/tour.log`
- `bin/baseline/run-tests-batched.log` (summary output)
- `bin/test-batches/batchK.build.log`, `bin/test-batches/batchK.run.log`
  (K = 1..5)

## Checkpoint 1.4

- Date: 2026-12-05. Commit: `d340dfb`. Build_Host, from a clean `bin/`
  (all build outputs removed, `bin/baseline/` kept).
- `scripts/build.sh release`: exit 0, 0 warnings, `bin/futbol.prg`
  267020 bytes, sha256
  `3b62b4fea375528f8b751914cda3635d9d8a330dde45e8010f9163e252007e6e`.
- `scripts/build.sh tour`: exit 0, 0 warnings, `bin/futbol-tour.prg`
  282060 bytes.
- `scripts/build.sh run-tests-batched`: exit 0, 0 warnings in the five batch
  builds, 5 batches (76, 68, 75, 82, 50), total 351 passed, 0 failed,
  0 errors, 191 s.
- Mac simulator (watcher, lazy Garmin start, downloads `bin/futbol.prg`
  without building, the same as `mac-sim.sh --no-build` after a build):
  - `ping` `20261206-030825-fb2617e8`: ok.
  - `screenshot` `20261206-030837-736c2d4b`: vivoactive 3 Music simulator
    shows the Futbol pre-match screen (ball icon, "Futbol", "GPS --",
    "HR --", "45 min × 2", "Press to start"). No error or crash screen.
  - `upload-logs` `20261206-030903-658dd605`: `latest.log` has only the
    header line with build hash `3b62b4fe…7e6e`, which matches
    `bin/futbol.prg`. No crashes or errors.
- Result: passes. Sizes, warnings and test totals equal the post-move pass
  condition above.
- Logs: `bin/checkpoint-1.4/{release,tour,run-tests-batched}.log` and
  `bin/test-batches/` (not committed).

## Checkpoint 2.10

- Date: 2026-12-06. Base commit: `a51d3da`, plus the phase 2 changes
  (shared vectors and fixtures, Match_Record schema, `tools/vectorgen/`,
  generated `garmin/test/Vec*Test.mc`). Build_Host.
- `scripts/vectors.sh check`: OK. 15 vector files, 35 vectors, 0 errors;
  45 Match_Record fixtures (6 valid, 29 invalid-schema, 10
  invalid-cross-field), 0 errors.
- `node tools/vectorgen/gen.mjs --self-test`: SELF-TEST PASSED.
- `scripts/build.sh release`: exit 0, 0 warnings, `bin/futbol.prg`
  267020 bytes, sha256
  `3b62b4fea375528f8b751914cda3635d9d8a330dde45e8010f9163e252007e6e`
  (identical to Checkpoint 1.4).
- `scripts/build.sh run-tests-batched`: exit 0, 0 warnings in the six batch
  builds, 6 batches (76, 68, 75, 82, 65, 21), total 387 passed, 0 failed,
  0 errors (351 Garmin tests plus 36 generated vector tests).
- Result: passes.
- Logs: `bin/checkpoint-2.10/{check,self,release,tests}.log` and
  `bin/test-batches/` (not committed).
