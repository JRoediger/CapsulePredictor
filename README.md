# CapsulePredictor

> [!WARNING]
> **For research use only — NOT a medical device.**
> CapsulePredictor is a research prototype. It has NOT been evaluated by any
> regulatory agency (FDA, EMA, MDR/CE, etc.) and MUST NOT be used to inform
> clinical decisions, treatment selection, DBS programming, surgical planning,
> or any other patient-care activity. The probability and confidence interval
> it returns are statistical estimates only and are not a substitute for
> clinical judgment by a qualified clinician. See [DISCLAIMER.md](DISCLAIMER.md)
> for full terms; the [LICENSE](LICENSE) (PolyForm Noncommercial 1.0.0)
> additionally restricts use to noncommercial purposes.

MATLAB add-on for [Lead-DBS](https://www.lead-dbs.org) that estimates the
probability of stimulation-induced motor contractions (capsular side effects)
for a chosen DBS stimulation setting. It applies the prediction model of
Roediger et al. (2026) to a patient's Lead-DBS electrode reconstruction: for
each of ten segments of the posterior limb of the internal capsule (PLIC)
it computes one feature, passes the ten features through the published PCA
loadings and generalized linear mixed-effects model (GLME), and returns the
marginalised motor contraction probability with a 95 % confidence interval.

Since version 0.2.0, CapsulePredictor implements all four feature sets of the paper's ablation
analysis so that they can be selected, compared and evaluated in other
centres:

| Feature set | Feature per PLIC segment | Simulation | Runtime per row* |
|---|---|---|---|
| `pam` (primary) | % activated fibres, axon-diameter weighted (OSS-DBS pathway activation modelling) | OSS-DBS FEM + axon models | ~10–15 min |
| `vta` | % fibres whose peak electric field is ≥ 200 V/m | OSS-DBS FEM only | ~1.5 min per contact configuration, then seconds |
| `efield` | mean per-fibre peak electric-field magnitude [V/m] | OSS-DBS FEM only | ~1.5 min per contact configuration, then seconds |
| `distance` | minimum Euclidean distance from the active contact to the segment [mm] | none | seconds |

\* measured on the validation workstation in the 0.2.0 release validation
(`docs/VALIDATION.md`); the E-field solve is cached per contact configuration
and shared by `vta` and `efield`. The PAM run passes the ten PLIC segments of a
hemisphere to OSS-DBS as one merged pathway and splits them afterwards, which
saves the per-pathway overhead without changing any per-axon result.

## Quickstart

```matlab
% once per MATLAB session (Lead-DBS v3 develop must already be on the path):
cd <path-to-CapsulePredictor>
setupPath

% optional, seconds, no patient data: checks the apply layer against golden rows
capsulePredictor_selftest('quick')

% open the GUI
capsulePredictor
```

The first time the GUI opens on a new setup it offers the installation self-test (about 10 minutes, a
synthetic patient, no patient data) and runs it in a background MATLAB while you work; the badge at the
bottom right shows its progress and then whether the installation reproduces the reference results.

Pick a Lead-DBS BIDS subject derivative folder, choose a feature set, click
**Add Row**, fill in amplitude and contact fractions, click **Run**. Results
are written to
`<patient>/stimulations/predictions/MotorContractions_Roediger2026/StimTable.mat`
after every completed row.

## Prerequisites

- MATLAB R2024a or newer with the Statistics and Machine Learning Toolbox.
- Lead-DBS v3 (`develop` branch) on the MATLAB path, with SPM12. CapsulePredictor calls Lead-DBS's
  headless OSS-DBS driver (`ea_genvat_butenko`) and records the Lead-DBS commit it ran with. It was
  validated against the commits listed in `src/env/check_leaddbs_compat.m`; other commits produce a
  warning, not an error.
- `git` on the system PATH (used once, when the OSS-DBS environment is built).
- Internet access for the first launch: miniforge (if Lead-DBS has not installed it yet), the pinned
  OSS-DBSv2 commit, its Python dependencies and NEURON are downloaded (several GB, 10-30 min).
- A postoperative Lead-DBS BIDS subject derivative folder (`.../derivatives/leaddbs/sub-XXX`) with a
  completed reconstruction.
- Windows, Linux or macOS. WSL and the pre-compiled OSS-DBS binaries are not supported; CapsulePredictor
  always uses its own environment, regardless of the OSS-DBS settings in your Lead-DBS preferences.

## Installation

1. Clone this repository to any local path.
2. In MATLAB, with Lead-DBS on the path:
   ```matlab
   cd <path-to-CapsulePredictor>
   setupPath
   ensure_capsule_ossdbs_env      % one-time: builds the pinned OSS-DBS environment (idempotent, resumable)
   capsulePredictor_selftest      % seconds: verifies Lead-DBS, the environment and the model
   capsulePredictor_selftest('full')   % ~10 min: end-to-end on a synthetic patient (also offered by the GUI)
   ```
   `ensure_capsule_ossdbs_env` is also called automatically on the first run, so step 2 can be skipped;
   running it explicitly shows the progress of the download.
3. On first launch the bundled `PLIC_Sahin2026` tract is copied into Lead-DBS's
   connectome folder, `<connectomes>/dMRI_MultiTract/` (`<leaddbs>/connectomes/` by default, or the
   folder set as `prefs.lc.datadir` in the Lead-DBS preferences); the first PAM run writes the merged
   one-file-per-hemisphere copy `PLIC_Sahin2026_merged_full_merged/` next to it.

What gets installed where:

| Component | Location | Shared with |
|---|---|---|
| miniforge | `~/.leaddbs/miniforge` (Lead-DBS's own installer and location) | Lead-DBS |
| OSS-DBSv2 environment, pinned to commit `ecd217b7` (branch `StimFit`) with ngsolve/netgen 6.2.2601, netgen-occt 7.8.1, numpy 2.4.6 | `~/.leaddbs/miniforge/envs/ossdbsv2-stimfit` | StimFit (same pins) |
| NEURON 8.2.7 | Windows: `~/.leaddbs/neuron` (Lead-DBS's location); Linux/macOS: inside the environment | Lead-DBS (Windows) |
| Environment stamp | `<env>/capsule_env_stamp.json` | - |

Lead-DBS's own `ossdbsv2` environment and its preference files are never modified. The environment
path is passed to Lead-DBS in memory (`options.prefs.ext_oss_env`) for each run.

Why a pinned environment: Lead-DBS installs OSS-DBSv2 unpinned and recreates its environment when it
bumps its own version tag. The model was trained on pathway activation tables from a fixed OSS-DBS
state; the pin keeps predictions reproducible. The numerics override is required because the pinned
commit's declared `ngsolve==6.2.2307` returns spatially constant fields with numpy 2.x.

## Self-test

```matlab
capsulePredictor_selftest                  % quick: seconds, no patient data
capsulePredictor_selftest('full')          % ~10 min, no patient data: every feature set end-to-end on a synthetic patient
capsulePredictor_selftest('full', patientDir)   % ~25 min, every feature set end-to-end on one of your patients
capsulePredictor_selftest('full', patientDir, 'Side', 'left')   % pin the hemisphere (default: first with a reconstruction)
```

**Installation self-test (`'full'` without a patient).** CapsulePredictor builds a synthetic Lead-DBS
subject on your machine from Lead-DBS's own MNI template (`capsule_phantom_subject`): the template T1 and
tissue masks in a deliberately distorted "native" space (tilt, stretch, offset and smooth local
deformations, also right at the target), the matching normalisation transforms, and two Medtronic
B33005 electrodes placed directly in that native space at the STN.
No patient data is involved and nothing extra is downloaded. It then runs distance, E-field and VTA at
1-5 mA and PAM at 4 mA through exactly the code the GUI uses and compares the probabilities and their
confidence intervals with reference values from the release workstation
(`tests/selftest_expected/phantom_v<N>.json`):

| Largest difference from the reference (probability or either CI bound) | Result |
|---|---|
| at most 0.01 | perfect |
| at most 0.05 | imperfect fit (warning: the installation works but does not reproduce the reference exactly) |
| more than 0.05 | fail |

The GUI offers this test once per setup (CapsulePredictor version, Lead-DBS commit, OSS-DBS
environment) and runs it in a separate MATLAB process, so the GUI stays usable; a network-licensed
MATLAB uses one more licence meanwhile. Click the badge for details, to run the test again or to stop
it. The result is kept in `<prefdir>/CapsulePredictor_selftest/`; the phantom (~265 MB) lives in
`<tempdir>/CapsulePredictor_selftest_phantom` and is deleted afterwards.

**Quick and patient levels.**
The quick level checks the Lead-DBS entry points CapsulePredictor calls, the `ext_oss_env` hook,
the environment against its pins, the per-segment feature aggregation against a stored golden vector and
the prediction layer against golden rows embedded in each model file. The full level additionally
verifies that Lead-DBS actually routes OSS-DBS to the pinned environment and runs two amplitudes per
feature set on the given patient and checks structural invariants (finite features, probability
inside its interval, probability rising with amplitude); reference values come from the phantom. The full level writes into `<patient>/stimulations/native/CapsulePredictor_selftest_*` and
removes those folders afterwards; it never touches `StimTable.mat`.

Every StimTable row records its provenance (`ToolboxVersion`, `ModelHash`, `EnvVersion`,
`LeadDBSCommit`, `Timestamp`), and each OSS-DBS run folder gets a `capsule_provenance.json`. Please
include these when reporting an issue.

## Uninstall

```matlab
capsule_env_uninstall                        % removes the pinned environment and the CapsulePredictor MATLAB preference
capsule_env_uninstall('What', 'all')         % also removes the PLIC_Sahin2026 copies (plain and merged) in Lead-DBS's connectome folder
capsule_env_uninstall('DryRun', true)        % lists what would be removed
```

NEURON is left in place by default because Lead-DBS's own OSS-DBS uses it; pass `'Neuron', true` to
remove it as well. StimFit shares the pinned environment and rebuilds it on its next run. Delete the
cloned folder to finish. Nothing is removed from Lead-DBS's preferences or from patient folders.

## Usage

```matlab
capsulePredictor()                 % opens a folder dialog
capsulePredictor(patientDir)       % uses the supplied path directly
```

The patient input is a Lead-DBS BIDS subject derivative folder
(`.../derivatives/leaddbs/sub-XXX/`) with a completed **postoperative**
electrode reconstruction. Four-contact ring electrodes and eight-contact
directional electrodes are supported; the number of contact columns is taken
from the reconstruction (`reco.props.elmodel`).

The GUI loads or creates `StimTable.mat` (see path above). Each row is one
stimulation setting evaluated with one model of the registry (see
[Models](#models) below):

- **Model** (toolbar dropdown) is the default for rows added with
  **Add Row**; the `FeatureSet` cell of every row can be changed in the
  table, so the same setting can be entered once per model and the
  predictions compared side by side. The dropdown lists the four published
  models first; they are the default.
- **Run** validates all rows (charge balance, positive amplitude, at least
  one cathode) and then processes every row whose `PredictedProb` is still
  NaN, in order, with the row's own feature set. The table is saved after
  every row; an interrupted batch resumes with the next unfinished row.
- Editing an input cell of a computed row clears its outputs, so it is
  recomputed on the next Run.
- **Verbose output** shows the full OSS-DBS / Lead-DBS console log.

Settings outside the trained regime (pulse width ≠ 60 µs, bipolar settings
with an anodic contact, i.e. case fraction ≠ +100 %, amplitude > 7 mA) trigger
a warning dialog before the run: the model still runs, but the predictions are
extrapolations and bipolar settings are not validated. Fractionated cathodic
settings over several contacts (case +100 %) run without a warning.

### StimTable columns

| Column | Meaning | Default |
|---|---|---|
| `Hemisphere` | `'left'` or `'right'` | `right` |
| `Amplitude_mA` | Stimulation amplitude (mA) | 0 (must be set) |
| `PulseWidth_us` | Pulse width (µs); locked at 60 (trained regime) | 60 |
| `IPG` | Case fraction in % (positive = anode); trained at +100 | +100 |
| `c1` … `cK` | Contact fractions in % (negative = cathode, positive = anode); `sum(c1..cK) + IPG` must be 0 | 0 |
| `FeatureSet` | Registry key of the model: `pam`, `vta`, `efield`, `distance` (published), or a StimFit-facing key such as `logfield_postop` (see [Models](#models)) | dropdown value |
| `PredictedProb` | Output: marginalised P(motor contraction) | NaN |
| `CI_lower`, `CI_upper` | Output: 95 % confidence interval on the probability scale | NaN |
| `PLIC_I` … `PLIC_X` | Output: the ten per-segment features that entered the model, anteromedial (I) to posterolateral (X); meaning given by `FeatureUnit` | NaN |
| `FeatureUnit` | Provenance: unit/definition of the `PLIC_*` columns for this row | |
| `ToolboxVersion` | Provenance: CapsulePredictor version that computed the row | |
| `ModelHash` | Provenance: SHA-256 prefix of the model file `reference_data/models/<FeatureSet>.mat` | |
| `EnvVersion` | Provenance: OSS-DBS environment identifier (`n/a` for `distance`) | |
| `LeadDBSCommit` | Provenance: commit of the Lead-DBS installation used | |
| `Timestamp` | Provenance: completion time (ISO 8601) | |
| `Runtime_min` | Provenance: feature-extraction time in minutes | |

Tables written by CapsulePredictor 1.x (no `FeatureSet`/provenance columns)
are migrated on load; the original file is kept as
`StimTable_backup_v1.mat` in the same folder.

### Models

Every model CapsulePredictor can run is one entry of the registry
(`src/helpers/stimtable_featuresets.m`) and one file
`reference_data/models/<key>.mat` (`SHA256SUMS` lists the checksums the
`ModelHash` column records). The StimFit-facing keys are
`<family>_<cohort>`; conductor and representation are fields of the entry:

| Key | Family | Conductor | Representation | Cohort | Needs |
|---|---|---|---|---|---|
| `pam` (default), `vta`, `efield`, `distance` | as named | SPM segmentation (ColeCole4); none for distance | lattice: one OSS-DBS solve per contact configuration, Lead-DBS 4D export | pooled intraop + postop (the paper) | pinned OSS-DBS env (not for `distance`) |
| `vta_postop`, `efield_postop`, `logfield_postop` | VTA, mean peak field, mean log(1 + peak field) | SPM segmentation (ColeCole4) | fastfield: the patient's StimFit E-field library (per-contact templates on the warped StimFit grid), superposed for any configuration | postop only | the StimFit library (below); no OSS-DBS run |

The published models are those of Roediger et al. 2026 (release 0.2.0). The
`*_postop` models are the StimFit-facing models: StimFit calls CapsulePredictor
with one of these keys and gets a prediction in seconds, because the fields
come from the library StimFit has already simulated. They need, per patient
and hemisphere, the files StimFit's preprocessing writes
(`generate_EF_in_native_ossdbs.m`, `warpmodeltonative.m`), in StimFit's
current layout or its legacy one (the current one is searched first):

```
<patient>/StimFit/cache/<model id>/native/grid_native_<left|right>.mat
<patient>/StimFit/cache/<model id>/native/elmov_mA_Heterogeneous_ColeCole4/c0<k>_a50_efield_<left|right>.mat   (k = 1..K)
<patient>/StimFit/native/...                                                                       (legacy, same names)
```

CapsulePredictor does not build this library itself. The GUI lists the
`*_postop` models only when at least one hemisphere has a usable library
(complete, held by one StimFit model, StimFit's side stamps naming this patient
and side; `stimfit_library_status`), together with a note that they run a
different processing pipeline; a `*_postop` row for a hemisphere without one is
refused before the run, with the reason. Outside the GUI such a row fails with
`fastfield_reference_fiber_max:noLibrary` naming the missing files. When the
basis is built, every template's field maximum must lie within 0.5 mm of its
own contact of the current reconstruction (`fastfield_library_check`): a
library computed before the electrode was re-localised is refused
(`fastfield_reference_fiber_max:libraryMismatch`); file dates cannot tell,
since Lead-DBS re-saves reconstructions without moving the electrode.
The first row of a hemisphere builds a per-fibre basis from the
templates (about half a minute, cached under `capsule_cache/fastfield_basis_*.mat`
and invalidated when the library or the warped PLIC changes); every further
row of that hemisphere takes seconds. Fastfield features are read from the StimFit grid
(linear interpolation), which gives per-fibre peaks about 5 % below the
lattice export the published models were trained on; the `*_postop` models
were therefore trained on that representation (CapsPAM
`scripts/main/export_models_stimfit_postop.m`) and must not be mixed with the
lattice engines. Validation of the representation and of the superposition in
`docs/VALIDATION.md`.

### StimFit API

StimFit uses one of the `*_postop` models as the side-effect constraint of its
optimizer, through three functions in `src/` (CapsulePredictor's `src/` on the
MATLAB path, Lead-DBS for the first PLIC warp of a patient):

```matlab
capsule_models()                                   % the models StimFit may use; logfield_postop is the default
M = capsule_load('logfield_postop', patientDir, 'left', library, 'CacheFile', f);   % once per hemisphere
p = capsule_prob(M, cdist);                        % cdist: K x n contact currents in mA (cathodic > 0)
```

`library` is `[]` (searched in the patient folder as above) or
`struct('gridFile', ..., 'templateFiles', {...}, 'simAmp_mA', 5)`. `M` is
plain data (about 40 MB), safe in a function handle and on parallel workers.
`capsule_prob` takes the amplitude as the sum of the cathodic currents,
superposes the per-contact fields, aggregates the model's feature and returns
the marginal probability, in the same functions the GUI uses for a StimTable
row: a row with the same contact weights gives the same number. One
evaluation takes about 6 ms on test lead A, a monopolar review of 80 settings
about 0.3 s (`docs/VALIDATION.md`).

## Output interpretation

`PredictedProb` is the population-average (marginalised over the hemisphere
random effects) probability that the setting elicits a motor contraction,
for a new patient without hemisphere-specific history. `CI_lower`/`CI_upper`
is the 95 % confidence interval of that probability. Both are computed by
`src/predict_capsule.m` from the compact model files, with the same
marginalisation as the analysis code (CapsPAM, `predict_core.m`); the
condition term is fixed to postoperative.

The `PLIC_*` columns are informational: the model internally uses the PCA
projection of these ten values. They are comparable across rows only within
the same feature set. For the `vta` feature set, an electrode far from the
capsule or a low amplitude can leave every segment at 0 % (no fibre reaches
200 V/m); the probability then comes from the model's amplitude term alone and
carries no spatial information. Prefer `pam` or `efield` in that situation,
which remain graded.

Rows a feature set cannot evaluate are completed with NaN outputs and a
stamped provenance rather than an error: the `distance` feature is defined
for a single cathodic contact only, so rows with more than one active
contact or an anodic contact return NaN (the reason is printed in the
Command Window). Such rows are not re-run on the next Run; edit an input
cell to reset them.

Intermediate OSS-DBS output of a row is kept under
`<patient>/stimulations/native/CapsulePredictor_<FeatureSet>_row_<NNN>_<timestamp>/`
and can be deleted once the StimTable row is complete. The E-field solve
used by the `vta` and `efield` feature sets is cached per contact
configuration under
`<patient>/stimulations/predictions/MotorContractions_Roediger2026/capsule_cache/`,
so rows that differ only in amplitude share one solve; the folder can be
deleted at any time (it is rebuilt on demand).

## Reproducibility and provenance

- **Model files.** `reference_data/models/{pam,vta,efield,distance}.mat`
  hold the fixed-effect estimates, their covariance, the random-effect
  covariance, the PCA loadings and a feature recipe, plus metadata
  (CapsPAM commit, date, cohort sizes). They contain no patient data. They
  are exported from the analysis repository
  [CapsPAM](https://github.com/JRoediger/CapsPAM) (`scripts/export_models_for_capsulepredictor.m`).
- **Simulation engine.** OSS-DBS v2 is pinned (branch `StimFit`, commit
  `ecd217b7`, plus the numerics override) in a dedicated conda environment
  that Lead-DBS's own environment management never touches. The training
  tables of the paper were produced with an earlier OSS-DBS development
  version; the deviation measured on test leads is reported in
  `docs/VALIDATION.md`.
- **Lead-DBS.** The release was validated against the Lead-DBS commit
  recorded in `docs/VALIDATION.md` and smoke-tested against the upstream
  `develop` branch at release time; the commit actually used is stamped into
  every StimTable row.
- **Tract.** The normative PLIC (`PLIC_Sahin2026`, 10 segments × 2 sides,
  1000 streamlines) is bundled under `connectome/` and is also part of the
  FOCUS atlas.

## Limitations

- **Postoperative electrodes only.** The condition term of the released
  models is fixed to postoperative. Intraoperative test electrodes based on
  surgical planning coordinates are not supported in this release.
- **Trained regime.** Monopolar stimulation, one active contact, pulse width
  60 µs, case fraction +100 %, amplitudes 0.5–7 mA. Other settings are
  extrapolations; bipolar settings, pulse widths other than 60 µs and
  amplitudes above 7 mA are flagged before the run, fractionated cathodic
  settings are not.
- **Normative anatomy.** The PLIC is a normative tract warped into patient
  space; residual normalisation error propagates into the features.
- **No external validation.** The model was developed and internally
  validated at a single centre (see the paper's Limitations).
- **Runtime.** On a typical workstation a `pam` row takes 10–15 min, a `vta`
  or `efield` row about 1.5 min for the first row of a contact configuration
  (one cached E-field solve) and seconds afterwards, a `distance` row seconds.
  A `*_postop` row takes about a minute for the first row of a hemisphere
  (basis from the StimFit library) and seconds afterwards, for any contact
  configuration.
- **The `*_postop` models are StimFit-facing.** They require the patient's StimFit
  E-field library and were trained postop-only; their validation record is
  the StimFit integration (docs/VALIDATION.md), not the paper.

## Troubleshooting

- **"is not supported by OSS-DBS yet!"** The reconstructed electrode model
  is outside the OSS-DBS support list. Check the `elmodel` field of the
  reconstruction file.
- **Environment errors on first run.** The dedicated OSS-DBS environment is
  created on first use and needs an internet connection; see *Installation*
  and run `capsulePredictor_selftest('quick')` afterwards.
- **Unbalanced row / no cathode.** All contact percentages plus IPG must sum
  to zero and at least one contact must be negative. The validator lists the
  offending rows.
- **"Existing StimTable has N contact columns".** A previously saved
  `StimTable.mat` was made for a different electrode. Delete or rename the
  old file in `stimulations/predictions/MotorContractions_Roediger2026/`.
- **Figures pop up during a run.** Lead-DBS sometimes opens figures; they
  are closed automatically when the batch ends.

## Citation

If you use CapsulePredictor in published work, please cite the paper and
the software release (see [CITATION.cff](CITATION.cff)):

> Roediger J, Butenko K, Krämer AP, Sahin IA, Behnke JK, Oxenford S,
> Schikora J, Perales M, Tuncer MS, Picht T, Al-Fatly B, Schneider GH,
> Dembek TA, Kühn AA. *Biophysical modeling of corticospinal tract
> activation predicts motor contractions in subthalamic deep brain
> stimulation.* npj Digital Medicine (2026).
> https://doi.org/10.1038/s41746-026-03640-z

> Roediger J. CapsulePredictor v1.0.1 (2026). Zenodo.
> https://doi.org/10.5281/zenodo.20025107

The simulation engine and the host platform carry their own citations:

> Butenko K, Bahls C, Schröder M, Köhling R, van Rienen U. OSS-DBS:
> Open-source simulation platform for deep brain stimulation with a
> comprehensive automated modeling. PLoS Comput Biol 2020;16(7):e1008023.

> Horn A, Li N, Dembek TA, et al. Lead-DBS v2: Towards a comprehensive
> pipeline for deep brain stimulation imaging. NeuroImage 2019;184:293–316.

## License

CapsulePredictor is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE): free for academic,
educational, governmental, charitable, public-research and personal
noncommercial use. Commercial use requires a separate written agreement with
the maintainer.

## Layout

```
CapsulePredictor/
├── setupPath.m                      # add toolbox folders to the MATLAB path
├── capsulePredictor_selftest.m      # quick / phantom / patient self-test
├── CHANGELOG.md  CITATION.cff  .zenodo.json  DISCLAIMER.md  LICENSE
├── reference_data/
│   ├── models/                      # compact models: pam, vta, efield, distance (published) + *_postop (StimFit-facing), SHA256SUMS
│   └── FirminLilacHistogram.mat     # axon-diameter histogram (Firmin et al. 2014)
├── connectome/
│   └── PLIC_Sahin2026/              # 20 segment .mat files (~10 MB), auto-copied into Lead-DBS's connectome folder
├── docs/
│   └── VALIDATION.md                # release validation on test leads, recorded commits
├── tests/                           # unit tests and self-test expected outputs
└── src/
    ├── capsulePredictor.m           # public entry point (GUI)
    ├── env/capsule_version.m        # version string
    ├── predict_capsule.m            # model apply layer (marginalised GLME + 95 % CI)
    ├── capsule_models.m, capsule_load.m, capsule_prob.m   # StimFit API (side-effect constraint)
    ├── extract_plic_activations.m   # ten-file OSS-DBS run -> diameter-weighted PAM features
    ├── extract_plic_activations_merged.m  # merged-pathway run -> per-segment features (default)
    ├── features/                    # compute_feature_{pam,vta,efield,distance,fastfield}.m, lattice + fastfield engines (fastfield_basis, fastfield_superpose), aggregators, prepare_patient_context.m
    ├── selftest/                    # phantom subject, test plan, background runner, GUI badge state
    ├── env/                         # pinned OSS-DBS environment, Lead-DBS compatibility check, provenance
    ├── helpers/                     # run_capsule_pipeline.m, stimtable_*.m, OSS-DBS option builders, PLIC merge helpers
    └── gui/                         # uifigure StimTable interface
```

## Reporting issues

Please report bugs, unexpected predictions or surprising GUI behaviour via
the GitHub issue tracker or directly to the maintainer
(jan.roediger@charite.de) with:

- the CapsulePredictor version (`capsule_version`) and the
  `LeadDBSCommit` / `EnvVersion` values of the affected row
- the StimTable row that failed (paste it from MATLAB or attach
  `StimTable.mat`; it contains no imaging data)
- the full MATLAB error / Lead-DBS log if available (tick **Verbose
  output** before re-running to capture it)
