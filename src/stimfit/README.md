# src/stimfit — StimFit-only helpers

These files are **not** part of the CapsulePredictor user path. Neither
`setupPath.m` nor `capsulePredictor.m` adds this folder; the GUI and
`run_capsule_pipeline.m` never call anything in it. They are kept because
[StimFit](https://github.com/JRoediger/StimFit) (`stimfit_main.m`,
`estimateCapsuleProb_PAM.m`) still resolves them via
`addpath(genpath('<CapsulePredictor>/src'))`.

They were speed hacks for StimFit's optimizer built on the interim
fixed-effects model of August 2026 and are superseded for CapsulePredictor
2.0 (StimFit will move to E-field/VTA models). They are not validated
against the 2.0 models and may stop working without notice.

| File | Purpose |
|---|---|
| `estimate_capsule_surrogate.m`, `build_capsule_surrogate.m`, `fit_capsule_surrogate_gps.m`, `update_capsule_surrogate_cache.m`, `capsule_eta_linear_coefs.m`, `build_fiber_sampling_grid.m` | GP surrogate of the capsule side-effect probability for fmincon |
| `build_options_for_pam_reduced.m`, `extract_reduced_plic_activations.m`, `predict_capsule_reduced.m` | reduced 3-tract, single-diameter PAM (model file no longer distributed) |
| `build_options_for_pam_merged_full.m`, `extract_merged_full_plic_activations.m`, `create_merged_tract_connectome.m`, `merge_tract_connectome_files.m` | 10 segments merged into one connectome file per side |
| `build_monrev_stimsets_batch.m`, `extract_stimsets_batch_activations.m`, `python/run_stimsets_floating.py` | OSS-DBS StimSets batching for the monopolar review |

| `build_options_for_efield.m`, `build_options_for_efield_colecole3gm.m`, `build_options_for_efield_colecole4gm.m` | E-field-only option builders of the August 2026 ablation precompute (homogeneous / grey-matter-only conductivity sensitivity cells). The 2.0 `vta`/`efield` engines derive their options from `build_options_for_pam` instead (SPM + Cole-Cole 4, as in the paper). The two ColeCole-GM variants additionally need shadow copies of two Lead-DBS functions that are not shipped. |

`build_options_for_pam.m` stays in `src/helpers/` because the 2.0 feature
engines use it; in 2.0 it uses the shared pinned environment via
`ensure_capsule_ossdbs_env()`.

`build_options_for_pam_merged_full.m` and `build_options_for_pam_reduced.m`
still call `ensure_stimfit_ossdbs_env()`, which CapsulePredictor 2.0 no
longer ships; StimFit resolves it from its own `D:\StimFit_v2\Helpers`
folder (same environment name and pin).
