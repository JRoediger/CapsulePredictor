# Self-test expectations

Consumed by `capsulePredictor_selftest.m`.

| File | Level | Content |
|---|---|---|
| `quick_golden.json` | quick | Synthetic OSS-DBS `Pathway_status_*.json` values and the expected Firmin-weighted segment vector. No patient data. |
| `phantom_v<N>.json` | full, no patient | End-to-end rows on the synthetic phantom subject (`capsule_phantom_subject`, rows from `capsule_selftest_plan`): expected probability / CI / 10 features, the phantom's native contact coordinates (a changed generator is detected and reported), three-level tolerances `prob_pass` 0.01 / `prob_fail` 0.05 plus `feat_abs`. Generated on the release workstation from `result.expected_candidate`. No patient data. |

Feature tolerances (`feat_abs` in `capsule_selftest_plan`, bounds from the 0.2.0 release validation, `docs/VALIDATION.md`): PAM 20 percentage points, VTA 35 percentage points, E-field 250 V/m, distance 1e-3 mm. Feature values may differ somewhat between OSS-DBS builds (meshing, lattice, axon seeding); the probability and CI thresholds are the primary criterion.

The StimFit-facing models (`*_postop`, fastfield representation) have no rows here: they read the patient's StimFit E-field library, which the phantom does not have. Their apply layer is checked against the golden rows in their model files (quick level), their feature engine by the data-free unit tests (`tests/test_capsule_api.m`, `tests/test_features.m`); on a patient folder with a StimFit library the full level adds the `superposition` and `stimfit_api` checks.

Apply-layer golden rows are not stored here: they live inside each `reference_data/models/<featureset>.mat` as `golden` (struct array with `feat` 1x10, `amplitude`, `prob`, `ci_low`, `ci_up`), exported by CapsPAM together with the model.

Phantom file: when `capsule_phantom_subject` or the rows in `capsule_selftest_plan` change, bump
`plan.phantomVersion` and regenerate the file (`capsulePredictor_selftest('full')` without stored
expectations writes the candidate `phantom_v<N>.json` to `tempdir`). Grading uses the file's own
`tol`, applied to the larger of |dp| and the deviation of either CI bound (`capsule_selftest_deviation`): <= `prob_pass` perfect, <= `prob_fail` imperfect fit (warning), otherwise fail; a feature
deviation above `feat_abs` fails the row.
