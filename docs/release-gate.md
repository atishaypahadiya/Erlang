# Release gate

- **Green runs.** A commit is tagged only when its last <!--n:gate-runs-->5<!--/n--> completed CI runs are all green.
- **Identical trace reports.** The trace reports of those runs, and of a local run on a second machine, must be identical apart from what each finding lists as measured.
- **Planted rows hold.** Every planted row's finding must be present in every run with the same rule, severity and fingerprint, and must never read "timing unreliable". No row with nothing planted may be an error or a warning.
- **Clock-dependent infos are set aside.** An info "timing unreliable" or "wait not observed" on a row with nothing planted is counted, not compared. The gate fails if one row has one in two or more runs, or one run has more than two of a kind.
- **Fits hold.** A planted row judged on a fitted heap slope needs a median R² at least half way from the judge's bar to 1, which is 0.95 for the trace's bar of 0.9.
- **Its limit.** The gate compares Erlang's own fixture runs. It says nothing about code outside the fixtures.

## On the v0.1.0 commit

Source: `scripts/release-gate.sh` run on 26 November 2026 against commit 9a18ae9, reading the artifacts of the five CI runs below and a local trace. The CI runs were on GitHub-hosted `ubuntu-24.04` runners with Node 22. The local trace ran on 21 November 2026 on a Mac under macOS 27.3 with Node v25.5.0 and Docker engine 29.8.2. CI ran the gate again on the tag, in the `release-gate` job of run 45830371978 on 26 November 2026, which passed; that job compares the five CI runs and not the local trace. CI does not check the copies of these figures on this page, because run data is not in the tree.

| CI run | Started (UTC) | Trigger | Conclusion |
| --- | --- | --- | --- |
| 44912473102 | 21 November 2026, 14:09 | push | success |
| 44915040697 | 21 November 2026, 14:39 | workflow_dispatch | success |
| 44917435140 | 21 November 2026, 15:06 | workflow_dispatch | success |
| 44920172878 | 21 November 2026, 15:37 | workflow_dispatch | success |
| 44922874323 | 21 November 2026, 16:08 | workflow_dispatch | success |

| Gate condition | Result |
| --- | --- |
| Trace reports identical across the five CI runs and the local trace | 38 reports identical across 6 runs |
| "Timing unreliable" infos on rows with nothing planted | 0 across 6 runs |
| Fit of L05's two planted trace rows, searchProducts and placeCart | R² 1.000 in each of 6 runs, against a bar of 0.9 and a margin of 0.95 |

## On the v0.2.0 commit

Source: `scripts/release-gate.sh` run on 7 December 2026 against commit 769365b, reading the artifacts of the five CI runs below and a local trace. The CI runs were on GitHub-hosted `ubuntu-24.04` runners with Node 22. The local trace ran on 7 December 2026 on a Mac under macOS 27.3 with Node v26.13.1 and Docker engine 29.8.2. CI ran the gate again on the tag, in the `release-gate` job of run 47818480086 on 7 December 2026, which passed; that job compares the five CI runs and not the local trace. That run was green on all 18 jobs. CI does not check the copies of these figures on this page, because run data is not in the tree.

| CI run | Started (UTC) | Trigger | Conclusion |
| --- | --- | --- | --- |
| 47793956675 | 7 December 2026, 09:49 | push | success |
| 47798993966 | 7 December 2026, 10:19 | workflow_dispatch | success |
| 47803590260 | 7 December 2026, 10:47 | workflow_dispatch | success |
| 47808170894 | 7 December 2026, 11:14 | workflow_dispatch | success |
| 47813267032 | 7 December 2026, 11:45 | workflow_dispatch | success |

| Gate condition | Result |
| --- | --- |
| Trace reports identical across the five CI runs and the local trace | 38 reports identical across 6 runs |
| "Timing unreliable" infos on rows with nothing planted | 0 across 6 runs |
| Fit of L05's two planted trace rows, searchProducts and placeCart | R² 1.000 in each of 6 runs, against a bar of 0.9 and a margin of 0.95 |

## On the v0.2.1 commit

Source: `scripts/release-gate.sh` run on 8 December 2026 against commit 786d0c3, reading the artifacts of the five CI runs below and a local trace. The CI runs were on GitHub-hosted `ubuntu-24.04` runners with Node 22. The local trace ran on 8 December 2026 on a Mac under macOS 27.3 with Node v26.13.1 and Docker engine 29.8.2. CI ran the gate again on the tag, in the `release-gate` job of run 48131212654 on 8 December 2026, which passed; that job compares the five CI runs and not the local trace. That run was green on all 18 jobs. CI does not check the copies of these figures on this page, because run data is not in the tree.

| CI run | Started (UTC) | Trigger | Conclusion |
| --- | --- | --- | --- |
| 48102859045 | 8 December 2026, 16:11 | push | success |
| 48108808794 | 8 December 2026, 16:40 | workflow_dispatch | success |
| 48114497418 | 8 December 2026, 17:07 | workflow_dispatch | success |
| 48120114294 | 8 December 2026, 17:35 | workflow_dispatch | success |
| 48125566258 | 8 December 2026, 18:03 | workflow_dispatch | success |

| Gate condition | Result |
| --- | --- |
| Trace reports identical across the five CI runs and the local trace | 38 reports identical across 6 runs |
| "Timing unreliable" infos on rows with nothing planted | 0 across 6 runs |
| Fit of L05's two planted trace rows, searchProducts and placeCart | R² 0.999 or above in each of 6 runs, against a bar of 0.9 and a margin of 0.95 |

## On the v0.2.2 commit

Source: `scripts/release-gate.sh` run on 9 December 2026 against commit 8facc55, reading the artifacts of the five CI runs below and a local trace. The CI runs were on GitHub-hosted `ubuntu-24.04` runners with Node 22. The local trace ran on 9 December 2026 on a Mac under macOS 27.3 with Node v26.13.1 and Docker engine 29.8.2. CI ran the gate again on the tag, in the `release-gate` job of run 48267413840 on 9 December 2026, which passed; that job compares the five CI runs and not the local trace. That run was green on all 18 jobs. CI does not check the copies of these figures on this page, because run data is not in the tree.

| CI run | Started (UTC) | Trigger | Conclusion |
| --- | --- | --- | --- |
| 48246623043 | 9 December 2026, 06:48 | push | success |
| 48250511577 | 9 December 2026, 07:15 | workflow_dispatch | success |
| 48254407300 | 9 December 2026, 07:43 | workflow_dispatch | success |
| 48258472107 | 9 December 2026, 08:11 | workflow_dispatch | success |
| 48262842633 | 9 December 2026, 08:38 | workflow_dispatch | success |

| Gate condition | Result |
| --- | --- |
| Trace reports identical across the five CI runs and the local trace | 38 reports identical across 6 runs |
| "Timing unreliable" infos on rows with nothing planted | 0 across 6 runs |
| "Wait not observed" infos on rows with nothing planted | 0 across 6 runs |
| Fit of L05's two planted trace rows, searchProducts and placeCart | R² 0.999 or above in each of 6 runs, against a bar of 0.9 and a margin of 0.95 |

A run of CI on the tagged tree has <!--n:ci-jobs-->18<!--/n--> jobs when it is a tag's run: the tests, the trace, the release gate, the list of load forms, one job for each load form but L05, and L05's own longer job. CI checks that count against the workflow file and the load forms.

## Why "wait not observed" is set aside

Source: the gate on commit 5f7840a and a control run, both on 9 December 2026 on GitHub-hosted `ubuntu-24.04` runners.

The gate on 5f7840a found an info "wait not observed" on L06's `POST /orders` in 2 of its 5 CI runs (48232968673 on the clean twin, 48236885996 on the planted twin), with gaps of 262.1 and 48.1 ms. None of the 20 CI runs of the earlier gates had one. Control run 48245287422 then ran the L06 trace alone, ten times on each of two commits, in parallel jobs.

| Commit | Runs with the info | Gaps |
| --- | --- | --- |
| 786d0c3 (v0.2.1) | 2 of 10 | 56.1 ms (planted twin), 34.8 ms (clean twin) |
| 5f7840a (0.2.2 before this rule) | 0 of 10 | none |

The released commit shows the info at the same rate, so the runners cause it and the release does not. The runner image and Node were the same that day as for the two gates before it.

| Runs | Runner image | Node |
| --- | --- | --- |
| The v0.1.0 gate's 5 CI runs, 21 November 2026 | 20261116.133.1 (2 runs), 20261116.376.1 (3 runs) | 22.23.5 |
| The v0.2.0 and v0.2.1 gates' 10 CI runs and 5 more on 882a4b4, 7 and 8 December 2026 | 20261129.29.1 | 22.23.5 |
| The 5 CI runs on 5f7840a and the 20 control jobs, 9 December 2026 | 20261129.29.1 | 22.23.5 |

The info turns on one gap of 20 ms between two retries sent back to back, which a stall on a shared runner can open. Errors and warnings are still compared exactly.

## Quality gates

| Gate | What fails it |
| --- | --- |
| Core pin (`scripts/core-pin-test.js`) | A file of the pinned shared core differs from its recorded SHA-256, or a file is added to or missing from `core/`. |
| Unit cases (`scripts/unit-test.js`) | Any case does not hold. |
| Fixture suite (`scripts/fixture-test.js`) | A planted defect is not caught, or anything else is reported on either twin, decoys included. |
| Fix test (`scripts/fix-test.js`) | An automatic fix does not clear its finding, adds a finding, or leaves a file that no longer parses. |
| CLI test (`scripts/cli-test.js`) | A documented invocation gives the wrong exit code or writes its report in the wrong place. |
| Self-scan (`scripts/self-scan.js`) | Erlang reports any finding on its own repository, or the report is not complete. |
| Hygiene test (`scripts/hygiene-test.sh`) | The commit hygiene check lets through a case it should refuse, or refuses one it should allow. |
| Load smoke (`scripts/load-smoke.sh`) | A twin does not start, take requests and write its raw output. It is skipped, with a message, when k6 or Docker is absent. |
| README numbers (`scripts/readme-numbers.js`) | A marked number in `README.md` or a page in `docs/` no longer matches its source. |
| Trace (CI job `trace`) | A planted row is not found, a row with nothing planted is reported, or a planted or decoy margin does not hold. |
| Headroom (CI job `trace`) | A load form's clean twin is too busy at a judged step's rate. |
| Load (CI jobs `load` and `load-long`) | A planted step is not found, a margin does not hold, a count's repeats disagree on the verdict, or a twin fails or refuses a request in a form that does not expect that twin's failures. |
| Release gate (`scripts/release-gate.sh`, and CI job `release-gate` on a tag) | Any of the last five runs is not green, two trace reports differ in anything not listed as measured, a planted row is missing or reads "timing unreliable", or a fit does not hold. |

The first nine gates run in `npm test`, and CI's `test` job runs `npm test`. CI runs on every push to `main` and every pull request, except those that change only Markdown, and on every pushed `v*` tag.
