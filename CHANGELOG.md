# Changelog

All notable changes to CapsulePredictor are documented here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions
follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.1.0] – 2026-12-16

Integration with StimFit v2: one E-field library per patient, CapsulePredictor
hosts every model option and StimFit selects a model by name (decisions
of 2026-10-29).
Installation self-test without patient data.

### Added
- Model registry (`stimtable_featuresets`): a registry key is the StimTable
  `FeatureSet` value and the model file name; every entry declares its
  family, conductor, representation and training cohort. The four published
  keys are unchanged and remain the default.
- Three StimFit-facing models, trained postop-only on the fastfield
  representation (CapsPAM `scripts/main/export_models_stimfit_postop.m`):
  `vta_postop`, `efield_postop`, `logfield_postop`
  (`reference_data/models/`, `SHA256SUMS`).
- Fastfield feature engine (`fastfield_reference_fiber_max`,
  `compute_feature_fastfield`): per-fibre peak fields superposed from the
  patient's StimFit E-field library (per-contact templates on the warped
  StimFit grid), basis cached per hemisphere, seconds per row for any
  contact configuration; no OSS-DBS run. `aggregate_logfield` for the
  log-field family. `stimfit_library_paths` locates the library.
- Conductor option `homogeneous` (ColeCole4 grey matter everywhere) for the
  simulation engines via a guarded path shadow of `ea_segment_MRI`
  (`capsule_homogeneous_override`); no model uses it yet.
- Self-test: registry-driven end-to-end rows; at the patient level, with a
  StimFit-facing model requested and a StimFit library present, a
  `superposition` check (basis against a direct solve of a fractionated
  configuration in the same representation, peak ratio within 3 %,
  |dp| <= 0.02); unit tests for the log-field aggregation and a
  synthetic-library superposition test.
- StimFit API (`capsule_models`, `capsule_load`, `capsule_prob`): StimFit's
  side-effect constraint. `capsule_load` prepares one model and hemisphere
  as plain data (model, warped PLIC, fastfield basis from the library given
  by StimFit or found in the patient folder); `capsule_prob` returns the
  marginal probability for contact currents, one setting or a matrix of
  settings, in the GUI's own functions. Self-test check `stimfit_api` (API
  and GUI agree bit for bit; time per evaluation); unit tests
  `tests/test_capsule_api.m` on synthetic libraries.
- The GUI offers the `*_postop` models only when the patient has a usable
  StimFit E-field library for at least one hemisphere (`stimfit_library_status`:
  complete set, one StimFit model, StimFit's side stamps naming this patient
  and side), with a note that they run a different processing pipeline;
  `*_postop` rows for a hemisphere without one are refused before the run.
- Library check when the fibre basis is built (`fastfield_library_check`): a
  library whose side stamps name another patient or side, or whose template
  field maxima lie more than 0.5 mm from the contacts of the current
  reconstruction (computed before the electrode was re-localised), raises
  `fastfield_reference_fiber_max:libraryMismatch`. Valid libraries measure
  0.01-0.15 mm.
- Shared fastfield core (`fastfield_basis`, `fastfield_superpose`,
  `aggregate_feature`): basis with the nodes outside the library dropped
  (exact), one interpolant triangulation per finite mask, vectorised
  superposition; the basis key also hashes the fibre nodes.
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

### Changed
- `stimfit_library_paths` finds the library in StimFit's current layout
  (`StimFit/cache/<model id>/native/`) before the legacy one, and takes the
  contact count from the files when none is given.
- Models without an OSS-DBS run (fastfield, distance) get a light patient
  context: no OSS-DBS options, environment check or connectome install.
- The `*_postop` models are retrained on features read from the patients'
  StimFit E-field libraries (model version 0.4-dev, CapsPAM `a89c833`). The
  first version was trained on the paper's field exports, which differ from
  the libraries the models read at run time (|dp| up to 0.67 on the training
  cohort, `docs/VALIDATION.md`). Leave-one-patient-out COD / AUC: VTA
  32.7 % / 0.956, E-field 34.1 % / 0.971, log E-field 31.0 % / 0.972.
- StimFit's default side-effect model (`capsule_models`) is `efield_postop`,
  the highest COD after the retraining (was `logfield_postop`).
- `*_postop` rows record the StimFit library that supplied their fields in
  the StimTable's `EnvVersion` column (model id or legacy layout, date of the
  newest template) instead of "n/a (no simulation)".
- `capsule_load` (StimFit's entry point) runs the same library check as the
  GUI path and refuses a mismatched library with `capsule_load:libraryMismatch`;
  `M.libraryCheck` holds the distances.
- Fibre basis cache format v3 (template maxima and side stamps recorded):
  existing `fastfield_basis_*.mat` files are rebuilt once, about half a minute
  per hemisphere; the features are unchanged.
- `predict_capsule` computes its Gauss-Hermite nodes once per session, and
  accepts an intercept-only random-effects block (1x1 `re_cov`, the
  postop-only models) besides the paper's 2x2 block.
- `run_capsule_pipeline` takes the conductor from the model's registry
  entry; the optional StimTable column `Conductor` still overrides it for
  the published SPM models (experimental runs).

### Removed
- `src/stimfit/` (capsule surrogate, reduced and merged-full PAM option
  builders, StimSets batch, `predict_capsule_reduced`, python helper) and the
  legacy 1.x calling form of `run_capsule_pipeline`: StimFit uses the API
  above instead.
- The reference-patient expectations (`tests/selftest_expected/reco_0a2a78a8dc95.json`) and the
  code that looked them up by reconstruction hash: the phantom now provides the end-to-end
  reference on every machine. `capsulePredictor_selftest('full', patientDir)` still runs on any
  subject folder and checks invariants. The rows of the StimFit-facing models in that file go with
  it: those models are covered by the golden rows in their model files and the data-free unit tests.

### Fixed
- Windows: Lead-DBS is no longer reported as locally modified (`+dirty`,
  `leaddbs_clean` warning) when the only differences are line endings, e.g.
  when a git without Git for Windows' configuration (NEURON's) comes first on
  the PATH.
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
