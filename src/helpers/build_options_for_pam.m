function options = build_options_for_pam(patientDir)
% BUILD_OPTIONS_FOR_PAM  Headless options struct for OSS-DBS pPAM with PLIC_Sahin2026.
%
% Loads BIDS-derived defaults via ea_prefs + ea_getptopts, then pins the
% butenko_* vatsettings to exactly the configuration used during training:
% McNeal1976 axons, 'damaged' intersection, prob_PAM = 9 fiber-diameter
% samples spanning 2-10 microns equidistant.
%
% Input
%   patientDir - absolute path to a Lead-DBS BIDS subject derivative folder.
%
% Output
%   options    - ready to pass to ea_genvat_butenko(S, options).

options = ea_prefs('');
options = ea_getptopts(patientDir, options);
options.native      = 1;
options.stimSetMode = 0;
options.orignative  = 1;
options.groupmode   = 0;

% Dedicated OSS-DBS environment shared with StimFit (OSS-DBSv2 branch StimFit
% @ ecd217b7 + numerics override), passed in memory only. Lead-DBS's
% ea_prepare_ossdbs checks use_wsl and oss_bin_path BEFORE ext_oss_env, so a
% user with WSL or a binary path configured in their own preferences would
% otherwise never reach the pinned environment; both are overridden here in
% memory. ea_prefs_user.m on disk is never touched. (Chat 2, 28 Oct 2026)
options.prefs.ext_oss_env  = ensure_capsule_ossdbs_env();
options.prefs.use_wsl      = false;
options.prefs.oss_bin_path = 'None';

% Every butenko_* field below is pinned explicitly so a colleague's prior
% Lead-DBS preferences cannot leak into the run. Values mirror the
% training-time configuration recovered from a historical oss-dbs_parameters.mat
% (Roediger 2026 cohort).
vs = options.prefs.machine.vatsettings;

% --- Pathway-Activation-Modeling switches -----------------------------
vs.butenko_calcPAM                 = 1;
vs.butenko_calcVAT                 = 0;
vs.butenko_connectome              = 'Multi-Tract: PLIC_Sahin2026';
vs.butenko_intersectStatus         = 'damaged';
vs.butenko_prob_PAM                = 1;
vs.butenko_probabilistic_parameter = 'Fiber Diameter';
vs.butenko_parameter_limits        = [2.0 10.0];
vs.butenko_N_samples               = 9;
vs.butenko_sampling_distribution   = 'Equidistant';

% --- Axon model ------------------------------------------------------
vs.butenko_axonModel               = 'McNeal1976';
vs.butenko_signalType              = 'Train';
vs.butenko_biphasic                = 0;
% PLIC_Sahin2026: 10 segments x 2 sides = 20 tracts. Training defaults
% were 20 mm axon length and 10 um fiber diameter (latter is overwritten
% per sample by ea_updatePAM_parameter when prob_PAM is on).
vs.butenko_axonLength              = 20 * ones(20, 1);
vs.butenko_fiberDiameter           = 10 * ones(20, 1);

% --- Tissue / electrode / conductivity -------------------------------
vs.butenko_segmAlg                 = 'SPM';
vs.butenko_cond_model              = 'ColeCole4';
vs.butenko_encapsulation           = 'None';
vs.butenko_removeElectrode         = 1;
vs.butenko_tensorData              = [];
vs.butenko_AdaptiveRef             = 0;
vs.butenko_adaptive_ethresh        = 0;

options.prefs.machine.vatsettings  = vs;
end
