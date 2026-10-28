# Disclaimer — research use only

**CapsulePredictor is a research prototype. It is NOT a medical device,
has NOT been evaluated by any regulatory agency (FDA, EMA, MDR/CE, etc.),
and MUST NOT be used to inform clinical decisions, treatment selection,
DBS programming, surgical planning, or any other patient-care activity.**

The probability and confidence interval returned by this tool are
statistical estimates from generalised linear mixed-effects models
(GLME) trained on a single-centre research cohort (Roediger et al.
2026). They have known limitations, including but not limited to:

- Trained only on monopolar, single-contact postoperative settings with
  pulse width 60 µs, case fraction +100 % and amplitudes of 0.5–7 mA.
  Predictions outside this regime are extrapolations.
- Supported only for postoperative electrodes reconstructed with
  Lead-DBS. Intraoperative test electrodes are not supported.
- The four selectable feature sets (pathway activation modelling, VTA,
  electric field, distance) differ in predictive performance; the
  comparison in the paper's ablation analysis applies to the development
  cohort only.
- The simulation engine (OSS-DBS) is pinned to a fixed commit for
  reproducibility, but it is not the identical version that produced the
  training data; the resulting deviation in the per-segment features was
  quantified on test leads (`docs/VALIDATION.md`) but is not zero.
- Based on a normative anatomical tract warped into patient space;
  electrode-localisation and normalisation errors propagate into the
  features.
- Not validated against any independent prospective cohort.

Any clinical decision must be made by a qualified clinician based on
the full clinical picture, established standards of care, and validated
medical devices.

By installing or using CapsulePredictor you acknowledge and accept
these limitations and that the authors and maintainer accept no
liability for any use of the software.
