function [options, boundaries, cfgLabel] = build_options_for_pam_reduced(patientDir)
% BUILD_OPTIONS_FOR_PAM_REDUCED  Headless options struct for OSS-DBS pPAM
% with the reduced 3-tract merged connectome (diam=4um fixed, true segments
% [I,V,VII] -- numeric CSTd indices [4,6,10], see
% project_tract_label_mirroring_bug memory for why this is not "[IV,VI,X]").
%
% Unlike build_options_for_pam.m (full 10-segment x 9-diameter Firmin
% sweep), this fixes a single diameter and points at ONE merged connectome
% file per side (Combined_reduced_IVVII_<side>.mat), so OSS-DBS runs one
% NEURON pass instead of ten -- see project_stimfit_computational_novelties
% memory for the validated tract-merging mechanism (2.6-3.9x speedup) this
% relies on. Measured: ~1.2 min/call vs the full model's much larger cost.
%
% Input
%   patientDir - absolute path to a Lead-DBS BIDS subject derivative folder.
%
% Output
%   options    - ready to pass to ea_genvat_butenko(S, options).
%   boundaries - struct array (fields: .tract, .startIdx, .endIdx) in
%                training column order [VII, V, I] -- pass this AND
%                cfgLabel straight to extract_reduced_plic_activations.m.
%   cfgLabel   - the label used to build the merged connectome, needed to
%                locate the Axon_state_Combined_<cfgLabel>_<side>.mat output.

FIXED_DIAM = 4.0;
CFG_LABEL  = 'reduced_IVVII';
% Training column order matches numeric CSTd subset [4,6,10] = segments
% [VII, V, I] in that exact order -- extract_reduced_plic_activations.m
% must be called with boundaries in this same order.
SEG_ROMAN_LIST = {'VII', 'V', 'I'};

% create_merged_tract_connectome.m lives in CapsPAM's research-scripts
% folder, not CapsulePredictor -- resolve defensively so callers (e.g.
% stimfit_main.m) don't need to know about this cross-project dependency.
if exist('create_merged_tract_connectome', 'file') ~= 2
    addpath(fullfile(capspam_root(), 'scripts'));
end
[connName, mergeBoundaries] = create_merged_tract_connectome(SEG_ROMAN_LIST, CFG_LABEL);
% create_merged_tract_connectome merges in the given list order, so
% mergeBoundaries is already [VII, V, I] -- reuse directly.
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
vs.butenko_prob_PAM                = 0;   % single fixed diameter, no sweep

vs.butenko_axonModel               = 'McNeal1976';
vs.butenko_signalType              = 'Train';
vs.butenko_biphasic                = 0;
% One combined file per side (nTractFiles=2), not per-segment.
vs.butenko_axonLength               = 20 * ones(2, 1);
vs.butenko_fiberDiameter             = FIXED_DIAM * ones(2, 1);

vs.butenko_segmAlg                 = 'SPM';
vs.butenko_cond_model              = 'ColeCole4';
vs.butenko_encapsulation           = 'None';
vs.butenko_removeElectrode         = 1;
vs.butenko_tensorData              = [];
vs.butenko_AdaptiveRef             = 0;
vs.butenko_adaptive_ethresh        = 0;

options.prefs.machine.vatsettings  = vs;

% Stashed for run_capsule_pipeline.m to detect reduced mode and locate the
% merged Axon_state output without the caller needing to thread these
% through separately. ea_genvat_butenko ignores unrecognized option fields.
options.reducedBoundaries = boundaries;
options.reducedCfgLabel   = cfgLabel;
end
