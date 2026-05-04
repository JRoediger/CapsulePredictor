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
probability of a postoperative motor (capsule) side-effect for a chosen DBS
stimulation setting. The pipeline runs OSS-DBS probabilistic PAM headlessly,
extracts per-segment internal-capsule activation, and applies the frozen
GLME model from Roediger et al. 2026 to return a probability with a 95 %
confidence interval.

## Quickstart

Before the first run make sure you pull the latest develop branch from Lead-DBS

```matlab
% one-time per MATLAB session:
cd <path-to-CapsulePredictor>
setupPath

% open the GUI by running
capsulePredictor
```

Pick a Lead-DBS BIDS subject derivative folder, click **Add Row**, fill in
amplitude / contacts / ..., click **Run**. Each row takes ≈ 10-20 min on a
typical workstation. Results land in
`<patient>/stimulations/predictions/MotorContractions_Roediger2026/StimTable.mat`.


## Limitations

- **Postoperative electrodes only.** The `cond` flag inside the released
  GLME is pinned to 1; intraoperative microelectrode predictions are not
  supported here.
- **Validated for pulse width = 60 µs.** 
- **Validated for monopolar IPG = +100 % only.** 
- **Each row takes ≈ 10-20 min on a typical workstation**

## Prerequisites

- Lead-DBS v3 develop branch (the OSS-DBS v2 entry point
  `ea_genvat_butenko` is required).
- MATLAB R2024a or newer (the GLME model was fit in R2024a).
- A postoperative Lead-DBS BIDS subject derivative folder
  (`.../derivatives/leaddbs/sub-XXX`) with a completed reconstruction.
- An OSS-DBS environment configured per the Lead-DBS docs (WSL,
  pre-compiled binaries, or a conda env named `OSS-DBSv2`).

## Installation

1. Clone or copy this repository to any local path.
2. Make sure Lead-DBS v3 (develop) is on your MATLAB path. The first call to
   `capsulePredictor` automatically copies the bundled `PLIC_Sahin2026`
   connectome into `<leaddbs>/connectomes/dMRI_MultiTract/PLIC_Sahin2026/`.
3. `cd` into the cloned folder, then run:
   ```matlab
   setupPath
   ```
   This adds the toolbox folders to your MATLAB path for the current session.

## Usage

```matlab
capsulePredictor()                 % opens a folder dialog
capsulePredictor(patientDir)       % uses the supplied path directly
```

The GUI loads or creates
`<patient>/stimulations/predictions/MotorContractions_Roediger2026/StimTable.mat`.
Add rows, fill in the columns below, then click **Run**. Predictions are
saved after every row (a crash mid-batch does not lose work).

### StimTable columns

| Column | Meaning | Default |
|---|---|---|
| `Hemisphere` | `'left'` or `'right'` | `right` |
| `Amplitude_mA` | Stimulation amplitude | — |
| `PulseWidth_us` | Pulse width (µs); validated at 60 | 60 |
| `IPG` | Case fraction in % (positive = anode); validated at +100 | +100 |
| `c1` … `c8` | Contact fractions in % (negative = cathode, positive = anode); the row must satisfy `sum(c1..ck) + IPG ≈ 0` | 0 |
| `PredictedProb` | Output: P(motor side effect) | NaN |
| `CI_lower`, `CI_upper` | Output: 95 % CI on probability scale (Wald, link-scale) | NaN |
| `PLIC_I` … `PLIC_X` | Output: Firmin-weighted % activation per CST segment used as model input | NaN |

For a 4-contact lead the GUI shows `c1..c4`; for an 8-contact directional
lead `c1..c8`. The number is taken from
`reco.props.elmodel` in the reconstruction file.

## Output interpretation

`PredictedProb` and the 95 % CI come from the postoperative GLME with PCA
inputs (`PCAtract_1..4`) computed from the 10 PLIC segment activations.
The CI is the link-scale Wald interval mapped back to probability scale,
i.e. exactly what MATLAB's `predict(...,'Alpha',0.05)` returns for the GLME.

The `PLIC_I..PLIC_X` columns are the Firmin-histogram-weighted fraction of
axons activated in each CST segment, after the "damaged" correction
recommended by the OSS-DBS team. They are mostly informational — the model
internally uses the PCA projection of these 10 features.

## Troubleshooting

- **"is not supported by OSS-DBS yet!"** The reconstructed electrode model
  is outside the OSS-DBS support list. Verify the `elmodel` field of the
  reconstruction.
- **OSS-DBS environment errors.** Configure WSL or `oss_bin_path` in
  Lead-DBS preferences before invoking CapsulePredictor.
- **Unbalanced row.** All contact percentages plus IPG must sum to zero
  (charge balance). The validator stops the run and lists offending rows.
- **"Existing StimTable has N contact columns".** A previously saved
  `StimTable.mat` was made for a different electrode. Delete or rename the
  old file in `stimulations/predictions/MotorContractions_Roediger2026/`.

## Citation

If you use CapsulePredictor in published work, cite:

> Roediger J. et al. (2026) — *manuscript reference here.*

The OSS-DBS engine carries its own citation:

> Butenko K. et al. (2020). *OSS-DBS: Open-source simulation platform for
> deep brain stimulation with a comprehensive automated modeling.*
> PLoS Comput Biol 16(7).

## License

CapsulePredictor is licensed under the
[PolyForm Noncommercial License 1.0.0](LICENSE) — free for academic,
educational, governmental, charitable, public-research, and personal
non-commercial use. Commercial use requires a separate written agreement
with the maintainer. See [LICENSE](LICENSE) for the full terms.

## Layout

```
CapsulePredictor/
├── setupPath.m
├── reference_data/
│   ├── trained_model.mat            # frozen GLME, PCA, calibration
│   └── FirminLilacHistogram.mat     # axon-diameter histogram
├── connectome/
│   └── PLIC_Sahin2026/              # 20 segment .mat files (~10 MB);
│                                    # auto-copied into Lead-DBS on first run
└── src/
    ├── capsulePredictor.m           # public entry
    ├── extract_plic_activations.m   # JSON -> wPAM
    ├── predict_capsule.m            # GLME predict + Wald CI
    ├── helpers/                     # internal helpers
    └── gui/                         # uifigure StimTable interface
```

## Reporting issues

This is a closed-cohort beta. Please report bugs, unexpected predictions,
or surprising GUI behaviour directly to the maintainer (jan.roediger@charite.de) with:

- the patient sub-folder name (`sub-XYZ`)
- the StimTable row that failed (paste it from MATLAB or attach
  `StimTable.mat`)
- the full MATLAB error / Lead-DBS log if available — tick the **Verbose
  output** checkbox in the GUI before re-running to capture it.
