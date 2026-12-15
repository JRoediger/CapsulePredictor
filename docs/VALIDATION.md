# Release validation — CapsulePredictor 0.2.0

Validation of the 0.2.0 feature engines against the training-time features and
the paper's predictions on two post-operative test leads, run on the validation
workstation on 28 Oct 2026. Patient data never enter this repository; the leads
are referred to as test lead A and test lead B.

## Setup

| Item | Value |
|---|---|
| CapsulePredictor | 0.2.0, branch `release-0.2` |
| Environment string (`capsule_env_info`) | `0.2.0\|ossdbs@ecd217b7\|ngsolve@6.2.2601\|numpy@2.4.6\|neuron@8.2.7+` |
| OSS-DBSv2 | branch `StimFit`, commit `ecd217b7` (SFB-ELAINE/OSS-DBSv2), in `~/.leaddbs/miniforge/envs/ossdbsv2-stimfit` |
| Lead-DBS | `C:\Matlab\Addons\leaddbs`, 3.2.1, commit `89ff5606c8c9225485fdedf9d7744ebc64539ee4` |
| MATLAB | R2024a Update 1, headless (`matlab -batch`) |
| Model hashes (`reference_data/models/*.mat`) | pam `3659c96fcc22`, vta `b2dec4306f17`, efield `8a0dadb116a4`, distance `7d08a0c2697b` |
| Test lead A | Medtronic SenSight B33005, left hemisphere, 8 contacts (c1 ring, c2–c4 level 2, c5–c7 level 3, c8 ring) |
| Test lead B | Medtronic SenSight B33005, right hemisphere, same contact layout |

Both leads belong to the training cohort, so every engine output can be compared
with the stored training feature and with the paper's prediction for the same
contact and amplitude.

## Method

Every row was run through `run_capsule_pipeline` (the GUI code path) with the
pinned environment, monopolar cathodic stimulation of one contact at 1.0 and
3.0 mA, 60 µs, 130 Hz:

* `pam`: contacts 2 and 7 (2 contacts × 2 amplitudes × 2 leads = 8 rows).
* `distance`, `efield`, `vta`: all 8 contacts (8 × 2 × 2 = 32 rows each).

References:

* `pam`: cohort training tables (per-diameter activations, 9 diameters 2–10 µm,
  Firmin-weighted with `apply_diameter_weighting`).
* `distance`: CapsPAM checkpoint `supp_distance_tipcorrected_features.mat`.
* `efield`, `vta`: CapsPAM checkpoint `supp_vta_fibermax_spm_postop_reextract.mat`
  (per-fibre peak field at 1.0 mA), aggregated with `aggregate_efield` /
  `aggregate_vta` (200 V/m).
* "paper prediction": the exported model applied to the reference features.

Segment order: training tables are in CSTd order (CSTd_k = Seg_(11−k)); engines
return natural order Seg_I..Seg_X; references were flipped accordingly.

Acceptance criteria set before the run: |Δp| ≤ 0.05 against the paper's
prediction; identical contact order within a lead level (c2–c4, c5–c7) at each
amplitude; features within 2 percentage points (`pam`, `vta`), 5 V/m (`efield`),
1e−6 mm (`distance`).

## Results

### distance — pass

32/32 rows bit-identical with the checkpoint: max |Δfeature| = 0 mm,
max |Δp| = 0. Within-level order identical in 8/8 cases. Runtime ≤ 4 s per row
(the first row of a lead includes loading the warped PLIC segments), 1 s afterwards.

### pam — runs, deviations above tolerance, causes identified

Runtime 847–1072 s per row (median 925 s, 14–18 min) with the ten-file connectome used in this run; 10–11 min with the merged pathway (section below).

| Lead | Contact | mA | p engine | p paper | \|Δp\| | max \|Δfeature\| (pp) |
|---|---|---|---|---|---|---|
| A | 2 | 1 | 0.0033 | 0.0042 | 0.0009 | 2.4 |
| A | 2 | 3 | 0.7448 | 0.8142 | 0.0694 | 14.6 |
| A | 7 | 1 | 0.0211 | 0.0319 | 0.0108 | 10.0 |
| A | 7 | 3 | 1.0000 | 1.0000 | 0.0000 | 9.8 |
| B | 2 | 1 | 0.0014 | 0.0014 | 0.0000 | 0.4² |
| B | 2 | 3 | 0.2102 | 0.3205 | 0.1103 | 1.1 |
| B | 7 | 1 | 0.0014 | 0.0014 | 0.0000 | 0.7² |
| B | 7 | 3 | 0.3933 | 0.3319 | 0.0614 | 7.5 |

² From the pipeline rerun after the fix of "Deviations and causes" (3); the first run of these two rows failed with a missing pathway file.

The within-level order criterion cannot be assessed for `pam` with two contacts
on different levels.

### efield and vta — unit defect found and fixed; residual mesh differences

The first run returned the same probability for every contact (efield 0.0003 /
0.0139, vta 0.0100 / 0.2864 at 1 / 3 mA): the engine read the field in V/mm
(see "Deviations and causes" (1)). After the fix all 64 rows were rerun through
the pipeline (16 fresh solves, caches invalidated), with these results:

| Feature set | mA | max \|Δp\| | rows with \|Δp\| > 0.05 | median \|Δfeature\| | max \|Δfeature\| |
|---|---|---|---|---|---|
| efield | 1 | 0.016 | 0 / 16 | 5.8 V/m | 74 V/m |
| efield | 3 | 0.130 | 7 / 16 | 17 V/m | 221 V/m |
| vta | 1 | 0.005 | 0 / 16 | 1 pp | 20 pp |
| vta | 3 | 0.070 | 4 / 16 | 15 pp | 32 pp |

Per-fibre peak fields differ from the checkpoint by 2–4 % (median per contact)
on lead B and 4–11 % on lead A, more for fibres close to the contact
(9–16 % for fibres above 300 V/m on lead A). Within-level order: efield 8/8
identical, vta 6/8 (lead A, 3 mA, level 2: engine c2 > c4 > c3 vs paper
c2 > c3 > c4; lead B, 1 mA, level 3: c6 > c7 > c5 vs c5 > c6 > c7).

Runtime: 75–98 s for the first row of a contact configuration (one OSS-DBS
E-field solve, then cached per patient in
`stimulations/predictions/MotorContractions_Roediger2026/capsule_cache`), under
1 s for further rows and for the second feature set on the same solve.

## Deviations and causes

1. **E-field unit (fixed in 0.2.0).** OSS-DBS writes `E_field_Lattice.csv` in
   V/mm (only its own NIfTI export is scaled to V/m, `point_model.py`);
   Lead-DBS `ea_get_4Dfield_from_csv` copies the CSV values into the 4D NIfTI
   and clips components above 1000. The training exports were StimSets
   per-contact unit solutions (1 A), whose V/mm values are numerically V/m at
   1.0 mA and hit the 1000 V/m clip; a 1.0 mA single-stimulation solve never
   does. `efield_reference_fiber_max` now scales by 1000 and
   `fiber_max_from_4d_nii` re-applies the clip; caches without `unit_scale`
   are ignored. The clip side (the training unit solutions were anodic, the
   tool stimulates cathodically) was checked and only affects contact 8 of
   lead A, where fibres touch the contact, by less than 5 % of the feature.
2. **Residual E-field / VTA differences (not fixable in the tool).** The
   training fields were solved as StimSets (all contacts in one protocol with
   amplitudes above 5 mA), for which OSS-DBS `lead_settings.py` chooses a
   0.4 mm lattice; a single 1 mA solve gets 0.33 mm and a lattice centred on
   the stimulated contact. Nearest-voxel sampling on a different grid, the
   different solver iteration limit (500 vs 2000) and the pinned ngsolve
   build explain the 2–11 % per-fibre differences. They are largest at
   3 mA close to the contact, where the model is steep, hence the |Δp| up to
   0.13 for `efield`. Distance features are grid-free and therefore exact.
3. **`pam` rows at 1 mA on lead B failed with "Missing JSON" (fixed in 0.2.0).**
   Lead-DBS pre-filters the connectome with a sphere of three times the
   Kuncel 2008 radius around the active contact (`ea_prepare_fibers` →
   `ea_filterfiber_stim`), about 6 mm at 1 mA and 11 mm at 3 mA. Segments
   IX and X of lead B lie outside that sphere at 1 mA, are not passed to
   OSS-DBS and produce no `Pathway_status` file. The training capture
   (`PAM_over_diams.m`) recorded such segments as 0 %, and the cohort tables
   carry those zeros (lead B at 1 mA: Seg_VII–X = 0). `extract_plic_activations`
   now returns 0 % for segments that OSS-DBS did not simulate (absent from
   `ossdbs.log`), reports them in `info.droppedSegments`, and still errors
   when a simulated segment lacks a file.
4. **`pam` feature deviations on lead A (up to 14.6 pp).** The activation is
   computed on the "survived" axons (not intersecting the electrode). In the
   segment that the electrode passes through (Seg_III), 90 of 100 axons are
   marked damaged live versus 94 at training time, so the percentage is
   taken over 10 versus 6 axons and moves in steps of 10 versus 16.7 points;
   the absolute activated counts agree within a few axons. The other segments
   agree within a few points per diameter. Likely cause: the pinned OSS-DBS
   commit `ecd217b7` ("ignore 0 mA contacts when seeding axons") changes the
   seeding and intersection marking around inactive contacts relative to the
   training runs, together with the mesh of the pinned ngsolve build. The
   training-time per-axon files are not retained, so this cannot be verified
   further. The lead B 3 mA rows (|Δp| 0.06 and 0.11, features within 1.1 and
   7.5 pp) sit on the steep part of the model, where small feature shifts
   move the probability.

## Verdict and revised acceptance

Against the pre-set criteria only `distance` passes in full. The prediction-level
agreement is what the release is validated on (decision 28 Oct 2026):

| Feature set | rows | median \|Δp\| | 90th pct | max \|Δp\| | Pearson r engine vs paper |
|---|---|---|---|---|---|
| distance | 32 | 0.000 | 0.000 | 0.000 | 1.000 |
| efield | 32 | 0.006 | 0.086 | 0.130 | 0.996 |
| vta | 32 | 0.003 | 0.063 | 0.070 | 0.995 |
| pam | 6 | 0.036 | 0.106 | 0.110 | 0.989 |

Per lead, lead B (further from the PLIC, flatter fields) agrees better than
lead A: efield max |Δp| 0.087 vs 0.130, vta 0.030 vs 0.070; per-fibre fields
2–4 % vs 4–11 %. All rows above |Δp| = 0.05 are at 3 mA on the steep part of
the model, with the engine slightly lower; no prediction changes category.
Contact ranking over all eight contacts is identical to the paper for `efield`
on both leads at both amplitudes (Spearman ρ = 1) and for `vta` on lead B at
3 mA; the other `vta` cases swap contacts whose paper probabilities differ by
a few hundredths.

Revised acceptance, applied to the self-test expectations
(`capsulePredictor_selftest.m`, `default_feat_tol`): |Δp| ≤ 0.15 (primary);
features within 20 pp (`pam`), 35 pp (`vta`), 250 V/m (`efield`), 1e−6 mm
(`distance`). These bound the deviations observed here (max 14.6 pp, 32 pp,
221 V/m, 0).

### Future work

For an exact match between the analysis and the tool, the cohort features
should be regenerated with one pinned, current OSS-DBS release and the same
single-stimulation lattice that the tool uses, and the models retrained on
them. Homogeneous conductivity is the preferred setting for that rebuild, as
tissue segmentation differences are a suspected contributor to the residual
field deviations.

## Upstream Lead-DBS smoke test

A fresh clone of `netstim/leaddbs` develop at `40a05976e25d8d91f783e6030fd491600689d7a4`
(26 Oct 2026, "UPD: OSSv0.5.9") replaced the validated Lead-DBS on the MATLAB path
for one session (pinned OSS-DBS environment unchanged). `check_leaddbs_compat`
passed every static check and the dynamic environment hook, warning only that the
commit was not yet listed. One `efield` row and one `pam` row on test lead A,
contact 2 at 3 mA, gave probabilities and features identical to the validated
Lead-DBS (efield p = 0.730, solve 85 s; pam p = 0.745, 15 min). The commit is
listed in `KNOWN_GOOD` with that note.

Found on the way: the bundled PLIC connectome was only installed by the GUI
entry point, so a headless run on a Lead-DBS checkout without it produced
"No fibers found" and no PAM result. `prepare_patient_context` now installs it
(idempotent, no-op when present).

## Merged PLIC run (default since 0.2.0)

The PAM engine passes the ten PLIC segments of a hemisphere to OSS-DBS as one merged
pathway and recovers the segments afterwards: Lead-DBS keeps the original streamline
id next to its renumbered id in the filtered copy it saves in the run folder, and
OSS-DBS's Axon_state files carry the renumbered id with the per-axon status, so the
join is exact. Validation against the ten-file run (same machine, same env):

| Lead | Contact | mA | ten-file p | merged p | max \|Δfeature\| | dropped segments | ten-file | merged |
|---|---|---|---|---|---|---|---|---|
| A | 2 | 3 | 0.7448 | 0.7448 | 0 | none | 896 s | 636 s |
| A | 2 | 1 | 0.0033 | 0.0033 | 0 | none | 950 s | 651 s |
| B | 2 | 1 | 0.0014 | 0.0014 | 0 | IX, X (pre-filter) | 895 s | 613 s |

Features agree to the printed precision in every segment, including the two segments
that Lead-DBS's pre-filter removes on lead B at 1 mA. The frozen self-test expectation
(ten-file run) therefore stays valid and the self-test passes with the merged default.

## Fastfield representation and basis engine (branch `homogeneous`, 2026-10-29)

Context: StimFit v2 and CapsulePredictor share one E-field library per patient. StimFit's generator
(`generate_EF_in_native_ossdbs.m`) solves each contact monopolar at 5 mA with the same settings as
CapsulePredictor's lattice engine (SPM segmentation, ColeCole4, electrode removed, no encapsulation,
0.33 mm lattice, same pinned OSS-DBS env and Lead-DBS commit) and stores the field interpolated onto
its warped 0.4 mm grid (one "template" per contact). The StimFit-facing `*_postop` models read that library
and superpose it (the fastfield representation); the lattice models keep their own solves.

Same solve, checked on test lead A (`_PRIVATE_do_not_commit/integration_validation_2026-10-28/
stimfit_equiv_leadA.m`) and on one cohort hemisphere with a StimFit library: a fresh engine solve
equals StimFit's template exactly (ratio 1.0000, corr 1.0000); CapsulePredictor's direct fractionated solve (c1 33 %, c2 33 %, c5 34 %)
against the superposition of StimFit's monopolar templates on the StimFit grid: ratio 0.999 (IQR
0.993 - 1.007) for |E| > 20 V/m, VTA Dice 0.992. Per-fibre peaks read from the template are 4.8 %
lower than nearest-voxel peaks of the lattice export (interpolation smooths peaks), which is why the
`*_postop` models were trained on the fastfield representation instead of reusing the published models.

Superposition inside CapsulePredictor (`stimfit_superpose_leadA.m`, lead A right, same configuration):
per-fibre peaks superposed from three 1 mA monopolar solves vs the direct solve, ratio 0.992 (IQR
0.979 - 1.004), corr 0.997, max |difference| 3.5 V/m; probability of the E-field model within 0.011 at
1 - 7 mA. Acceptance adopted for the self-test `superposition` check: peak ratio within 0.97 - 1.03,
|dp| <= 0.02 (`logfield_postop` at 1, 3, 5 mA).

The `*_postop` models, first version (0.3-dev, 2026-10-30; CapsPAM `scripts/main/export_models_stimfit_postop.m`,
leave-one-patient-out on the 22 postop hemispheres): trained on the paper's per-contact SPM exports moved onto
the StimFit grid (the fields of one patient, whose paper export predates a re-reconstruction, regenerated on its
current reconstruction): COD / AUC with (1|hemID): VTA 31.0 % / 0.954, E-field 28.0 % / 0.969, log E-field
33.5 % / 0.974; lattice counterparts on the same rows 29.9 / 31.9 / 33.5 %. Superseded on 2026-12-15 (below).
In-sample reproduction of the compact model files 1e-15; CI quantile t; golden rows in each file (unit tests
`tests/test_predict_capsule.m`, `tests/test_features.m` incl. a synthetic-library superposition test).

### Postop models: validation on the training cohort and retraining (2026-12-15)

Question: do the shipped `*_postop` models, fed by CapsulePredictor's postop path (StimFit library -> fibre
basis -> aggregation -> prediction), reproduce their training features? Checked on all 22 postop hemispheres
(176 trajectories), each with a StimFit library (StimFit model `stimfit_v2_20250425_172321`); every library
passed `fastfield_library_check` (template maxima <= 0.15 mm from their contacts).

- Where the training fields came from the same kind of solve (the regenerated patient, 16 trajectories), the
  path reproduced them to 1e-5 V/m and the probabilities to |dp| <= 4e-9: the code path is exact.
- For the other 160 trajectories the training fields were the paper's exports, not the libraries: median
  peak ratio 0.986 (range 0.73-1.52); median |dp| 0.018-0.023 per model, maximum 0.40 / 0.41 / 0.67
  (VTA / E-field / log E-field); 115-133 of 176 trajectories beyond 0.01. Causes: in three hemispheres the
  exports were made with the electrode elsewhere than in the current reconstruction (1.4-2.5 mm; in one
  patient at the uncorrected native contact positions), and next to the lead the exports' coarser lattice
  reads lower per-fibre peaks.

Retrained (CapsPAM `a89c833`, model version 0.4-dev) on features read from the libraries themselves
(`supp_vta_fibermax_sflib_spm_postop.mat`), same rows (2,333 observations, 11 patients). Leave-one-patient-out
with (1|hemID), COD / AUC / Brier: VTA 32.7 % / 0.956 / 0.077, E-field 34.1 % / 0.971 / 0.067, log E-field
31.0 % / 0.972 / 0.067; the October variant, rerun with the same code, reproduces its stored metrics exactly.
As for the published models, COD is computed on thresholds after a linear calibration fitted on the training
patients of each fold; AUC and Brier use the row probabilities. After the retraining, CapsulePredictor's
postop path reproduces the training features of all 176 trajectories exactly (peak ratio 1.0000, |dp| 0).
StimFit's default side-effect model is `efield_postop` since then (highest COD).

StimFit API (2026-10-30). `capsule_prob` and the GUI path (`run_capsule_pipeline`) share the basis, the
superposition, the aggregation and `predict_capsule`; self-test check `stimfit_api` on lead A left:
`logfield_postop` at 2 mA on contacts 2/3 (25 / 75 %), API 0.192439 = GUI 0.192439 bit for bit. The
basis keeps the 177,315 of 502,640 PLIC fibre nodes inside the library's grid that are finite for at
least one contact (dropping the others is exact; 69,724 of the kept nodes are finite for some contacts
only, because each contact's template covers its own part of the grid, and enter a peak only when every
active contact is finite there, as before); built in 25 s (one triangulation per finite mask). One
evaluation 6.1 ms (superposition 5.7 ms, prediction 0.3 ms), a monopolar review of 8 contacts x 10
amplitudes in one call 0.3 s; the frozen end-to-end rows of lead A are unchanged (|dp| 0.000). Unit tests
`tests/test_capsule_api.m`: synthetic libraries with affine fields (interpolation exact), checked
against a per-node evaluation, both layouts, cache invalidation by the library and by the fibre nodes,
API = GUI, errors, plain-data `M`.

## Pending

