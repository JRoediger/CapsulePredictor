# Changelog

All notable changes to CapsulePredictor are documented here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions
follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Installation self-test without patient data: `capsulePredictor_selftest('full')` builds a synthetic
  Lead-DBS subject from Lead-DBS's own MNI template on the user's machine (`capsule_phantom_subject`;
  deformed native space incl. non-linear deformation in the target region, matching ANTs transforms,
  bilateral B33005 placed in native space) and runs distance, E-field and VTA at 1-5 mA and PAM at
  4 mA end to end (~10 min). Results are graded against
  `tests/selftest_expected/phantom_v1.json` on the larger of the probability and CI-bound
  deviations: <= 0.01 perfect, <= 0.05 imperfect fit (warning), otherwise fail.
- The GUI offers this self-test once per setup (CapsulePredictor version, Lead-DBS commit, OSS-DBS
  environment), runs it in a background MATLAB process while the GUI stays usable, shows progress with
  an estimate of the time left, and keeps a self-test badge (passed / imperfect fit / failed / not run)
  in the status bar.
- The phantom references (`tests/selftest_expected/phantom_v1.json`) were frozen on the validation
  workstation (Windows 11, MATLAB R2024a, Lead-DBS 89ff5606c, env 0.2.0). A second workstation
  (Linux, R2024b) reproduces every row within 0.0065, so all 16 rows grade as perfect there.

### Removed
- The reference-patient expectations (`tests/selftest_expected/reco_0a2a78a8dc95.json`) and the
  code that looked them up by reconstruction hash: the phantom now provides the end-to-end
  reference on every machine. `capsulePredictor_selftest('full', patientDir)` still runs on any
  subject folder and checks invariants.

### Fixed
- The merged PLIC connectome file is written under a temporary name and renamed, so a second MATLAB
  process never reads it half-written.

## [1.0.1] – 2026-12-08

Bug-fix release. Models, feature engines and predictions are unchanged
from 1.0.0.

### Fixed
- The PLIC_Sahin2026 tract is installed into, checked in and uninstalled
  from Lead-DBS's connectome folder (`ea_getconnectomebase`: the
  `prefs.lc.datadir` preference when set), the folder OSS-DBS reads tracts
  from. Up to 1.0.0 these used `<leaddbs>/connectomes` regardless, so on
  installations with a separate connectome folder the self-test warned
  `0/20 segment files` on every run, the uninstaller missed the merged copy,
  and `build_options_for_pam(..., 'Merged', false)` could not find the
  tract. A copy left inside the Lead-DBS folder by earlier versions is not
  touched; `capsule_env_uninstall('What', 'all')` offers it for removal.
- The Lead-DBS compatibility check reported SPM12 as present whenever any
  folder named `spm` was on the path (Lead-DBS contains one); it now
  requires `spm_vol`.
- `capsulePredictor_selftest('full', ...)` crashed with "A field named
  'result' doesn't exist" when every end-to-end row failed, hiding the
  reasons; it now reports them.
- `tests/test_predict_capsule.m`: golden-row tolerance 1e-10, as the
  self-test (1e-12 failed on Linux by floating-point rounding).

## [1.0.0] – 2026-12-08

Publication release accompanying Roediger et al., npj Digital Medicine
(2026), https://doi.org/10.1038/s41746-026-03640-z. Models, feature engines and predictions are
identical to 0.2.0; the 0.2.0 release validation (`docs/VALIDATION.md`)
applies unchanged.

### Changed
- Self-test expectation files are keyed by the reconstruction hash alone
  (`tests/selftest_expected/reco_<sha256[1:12]>.json`) and no longer carry
  a subject identifier in their name or content; the pseudonymous subject
  code has also been removed from the repository history.
- Citation metadata: article DOI, publication status, author order as in
  the published article.

## [0.2.0] – 2026-10-29

Resubmission version (0.1 was the pre-publication beta); 1.0.0 follows at
publication.

Release accompanying the revised manuscript (Roediger et al., npj Digital
Medicine). Everything a reviewer needs to run the tool should now work
out of the box; see `docs/VALIDATION.md` for the release validation.

### Fixed (found in the release validation, `docs/VALIDATION.md`)
- E-field and VTA features: the Lead-DBS 4D export of a 1 mA solve holds
  V/mm (OSS-DBS `E_field_Lattice.csv` unit); the engine now scales it to
  V/m and re-applies Lead-DBS's 1000 V/m clip, matching the training
  exports (StimSets 1 A unit solutions). Older per-patient E-field caches
  (`capsule_cache/efield_ref_*.mat` without `unit_scale`) are ignored.
- PAM: segments that Lead-DBS's amplitude-dependent pre-filter sphere
  excludes before OSS-DBS runs (no `Pathway_status` file) are 0 %, as in
  the training tables, instead of an error.

### Changed
- PAM runs the ten PLIC segments of a hemisphere as ONE merged OSS-DBS
  pathway and recovers the segments afterwards from the original streamline
  ids (`extract_plic_activations_merged.m`); per-axon results, features and
  probabilities are identical to the ten-file run (docs/VALIDATION.md), at
  10–11 instead of 15 min per row. `build_options_for_pam(dir, 'Merged',
  false)` keeps the ten-file connectome.
- GUI: fractionated cathodic settings run without a warning; any anodic
  contact (case fraction other than +100 %) is flagged as a bipolar setting
  outside the trained regime and not validated. Shorter banner and runtime
  hints.

### Added
- Four selectable feature sets, matching the paper's ablation analysis:
  ten-segment pathway activation modelling (`pam`, primary), VTA at
  200 V/m (`vta`), mean per-fibre peak E-field (`efield`) and
  contact-to-segment distance (`distance`). Feature-set dropdown in the
  GUI, `FeatureSet` column per StimTable row, one compact model file per
  feature set in `reference_data/models/`.
- Marginalised predictions: the models carry the paper's
  condition-specific hemisphere random effects (`(cond|hemID)`) and
  predictions are marginalised over them, identical to the analysis code
  (CapsPAM `predict_core.m`), with a 95 % confidence interval.
- Provenance columns per StimTable row: `FeatureUnit`, `ToolboxVersion`,
  `ModelHash`, `EnvVersion`, `LeadDBSCommit`, `Timestamp`, `Runtime_min`.
- Dedicated, pinned OSS-DBS environment (shared with StimFit): OSS-DBSv2
  branch `StimFit` @ `ecd217b7` with the numerics override (ngsolve/netgen
  6.2.2601, netgen-occt 7.8.1, numpy 2.4.6), created on first use and
  passed to Lead-DBS in memory (`options.prefs.ext_oss_env`); Lead-DBS's
  own environment and preferences are never modified.
- Lead-DBS compatibility check at launch (entry points, `ext_oss_env`
  support, electrode model) with the Lead-DBS commit recorded.
- Install self-test: `capsulePredictor_selftest('quick')` (seconds, no
  data) and `capsulePredictor_selftest('full', patientDir)` (~30 min,
  compared against stored expected outputs).
- Runtime hint per feature set in the GUI and the progress dialog;
  explicit notice that only postoperative reconstructions are supported.
- Rows a feature set cannot evaluate (e.g. `distance` with more than one
  active contact or an anodic contact) complete with NaN outputs and
  stamped provenance instead of aborting the batch.
- The E-field solve behind the `vta`/`efield` feature sets is cached per
  contact configuration under `.../MotorContractions_Roediger2026/capsule_cache/`;
  rows differing only in amplitude share one solve.
- Editing an input cell of a computed row clears its outputs so that it is
  recomputed; the validator now also rejects rows without a cathode and
  warns on multi-contact settings and amplitudes above 7 mA.
- Automatic migration of 1.x `StimTable.mat` files (backup kept as
  `StimTable_backup_v1.mat`).
- `CITATION.cff`, `.zenodo.json`, this changelog, `docs/VALIDATION.md`,
  unit tests under `tests/`.

### Changed
- `run_capsule_pipeline` dispatches to the feature engines in
  `src/features/` and takes the feature set as an argument; the 1.x
  positional form (`row, stimLabel, patientDir, options, model, verbose`)
  is still accepted for StimFit.
- `predict_capsule` works from the compact model schema (fixed effects,
  covariance, random-effect covariance, PCA) for any feature set.
- `trained_model.mat` replaced by `reference_data/models/<featureset>.mat`.
- README restructured (prerequisites, installation, self-test, feature
  sets, provenance, uninstall).

### Removed
- The 1.x `trained_model.mat` (full GLME object including the cohort
  design matrix) and the interim compact fixed-effects model are no longer
  distributed; the repository history was rewritten to remove them.
- The reduced-tract model file `trained_model_reduced_diam4_IVVII.mat`.
- Lead-DBS worktree pinning (Windows-only); replaced by the compatibility
  check and recorded commit.
- The WSL route for OSS-DBS is not supported; native environments only.

### Moved
- StimFit-only helpers (GP surrogate, reduced-tract and merged-tract
  pipelines, StimSets batching, floating-contact StimSets runner) to
  `src/stimfit/`. They are not on the CapsulePredictor path and are not
  used by the GUI.

## [0.1-beta] – 2026-05-03

Initial reviewer release: GUI, ten-segment PAM via OSS-DBS, fixed-effects
prediction with Wald confidence interval, bundled PLIC_Sahin2026 tract.
