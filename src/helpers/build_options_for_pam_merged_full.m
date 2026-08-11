function [options, boundaries, cfgLabel] = build_options_for_pam_merged_full(patientDir)
% BUILD_OPTIONS_FOR_PAM_MERGED_FULL  Headless options struct for OSS-DBS
% pPAM with the FULL 10-segment model, but all 10 segments merged into ONE
% connectome file per side (instead of build_options_for_pam.m's 10
% separate files), so each of the 9 diameter samples runs ONE NEURON pass
% instead of ten. Keeps the full 9-diameter Firmin sweep (prob_PAM=1) --
% unlike build_options_for_pam_reduced.m, no tract-count reduction and no
% diameter fixing, so this should be a pure speedup with NO accuracy
% tradeoff (same anatomical coverage, same diameter sweep as the
% established full model).
%
% NOT YET VALIDATED against a separate/unmerged full-model run -- unlike
% the reduced-model merge (validated exact-match earlier this session),
% merging has never been tested together with OSS-DBS's internal prob_PAM
% diameter-sweep mode. Treat output with appropriate caution until
% cross-checked (see extract_merged_full_plic_activations.m's caller).
%
% Input
%   patientDir - absolute path to a Lead-DBS BIDS subject derivative folder.
%
% Output
%   options    - ready to pass to ea_genvat_butenko(S, options).
%   boundaries - struct array (fields: .tract, .startIdx, .endIdx) in
%                natural segment order [I,II,...,X] -- pass this AND
%                cfgLabel to extract_merged_full_plic_activations.m.
%   cfgLabel   - the label used to build the merged connectome.

CFG_LABEL = 'full_merged';
SEG_ROMAN_LIST = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};

% create_merged_tract_connectome.m is a sibling in src/helpers (moved here
% from CapsPAM), so it is already on the path wherever this function is.
[connName, mergeBoundaries] = create_merged_tract_connectome(SEG_ROMAN_LIST, CFG_LABEL);
boundaries = mergeBoundaries;
cfgLabel   = CFG_LABEL;

options = ea_prefs('');
options = ea_getptopts(patientDir, options);
options.native      = 1;
options.stimSetMode = 0;
options.orignative  = 1;
options.groupmode   = 0;
options.prefs.ext_oss_env = ensure_stimfit_ossdbs_env();

vs = options.prefs.machine.vatsettings;

vs.butenko_calcPAM                 = 1;
vs.butenko_calcVAT                 = 0;
vs.butenko_connectome              = ['Multi-Tract: ', connName];
vs.butenko_intersectStatus         = 'damaged';
vs.butenko_prob_PAM                = 1;   % keep the full 9-diameter Firmin sweep
vs.butenko_probabilistic_parameter = 'Fiber Diameter';
vs.butenko_parameter_limits        = [2.0 10.0];
vs.butenko_N_samples               = 9;
vs.butenko_sampling_distribution   = 'Equidistant';

vs.butenko_axonModel               = 'McNeal1976';
vs.butenko_signalType              = 'Train';
vs.butenko_biphasic                = 0;
% One combined file per side (nTractFiles=2), not 10/20 -- matches
% build_options_for_pam.m's per-tract axonLength (20mm), fiberDiameter
% gets overwritten per-sample by ea_updatePAM_parameter when prob_PAM is on.
vs.butenko_axonLength               = 20 * ones(2, 1);
vs.butenko_fiberDiameter            = 10 * ones(2, 1);

vs.butenko_segmAlg                 = 'SPM';
vs.butenko_cond_model              = 'ColeCole4';
vs.butenko_encapsulation           = 'None';
vs.butenko_removeElectrode         = 1;
vs.butenko_tensorData              = [];
vs.butenko_AdaptiveRef             = 0;
vs.butenko_adaptive_ethresh        = 0;

options.prefs.machine.vatsettings  = vs;

% Distinct field names from build_options_for_pam_reduced.m's
% reducedBoundaries/reducedCfgLabel -- this is full 10-segment coverage
% with the 9-diameter sweep, needs a different extraction function
% (extract_merged_full_plic_activations.m) and the ORIGINAL predict_capsule.m
% (10-wide, natural-order flip), not predict_capsule_reduced.m. See
% run_capsule_pipeline.m's three-way branch.
options.mergedBoundaries = boundaries;
options.mergedCfgLabel   = cfgLabel;
end
