function options = build_options_for_efield_colecole4gm(patientDir)
% BUILD_OPTIONS_FOR_EFIELD_COLECOLE4GM  Headless options for OSS-DBS
% E-field-only export using the real ColeCole4 dielectric model, with the
% tissue segmentation forced to Gray Matter everywhere (homogeneous
% medium, but using actual GM dispersion physics rather than a generic
% 'Constant' conductivity).
%
% Identical to build_options_for_pam.m's training-time electrode/axon/
% segmentation configuration, except:
%   - butenko_calcPAM = 0        (E-field only, no axon modeling needed)
%   - butenko_calcVAT = 1        (export E-field NIfTIs)
%   - butenko_cond_model = 'ColeCole4' (explicit; matches training default)
%   - options.forceGrayMatterOnly = true -- consumed only by the local
%     tools/vendor_overrides/ea_segment_MRI.m shadow copy, which flattens
%     segmask.nii to Gray Matter (index 1) *after* the normal SPM
%     segmentation runs. No other pipeline/solver setting is touched.
%   - options.skipMNIExport = true (native space only; consumed by the
%     tools/vendor_overrides/ea_convert_ossdbs_VTAs.m shadow copy)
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

options.forceGrayMatterOnly = true;
options.skipMNIExport       = true;

vs = options.prefs.machine.vatsettings;

% --- Pathway-Activation-Modeling switches: OFF (not needed) ------------
vs.butenko_calcPAM                 = 0;
vs.butenko_calcVAT                 = 1;
vs.butenko_connectome              = 'Multi-Tract: PLIC_Sahin2026';  % unused when calcPAM=0
vs.butenko_intersectStatus         = 'damaged';
vs.butenko_prob_PAM                = 0;
vs.butenko_probabilistic_parameter = 'Fiber Diameter';
vs.butenko_parameter_limits        = [2.0 10.0];
vs.butenko_N_samples               = 1;
vs.butenko_sampling_distribution   = 'Equidistant';

% --- Axon model (unused when calcPAM=0, kept for parity/logging) -------
vs.butenko_axonModel               = 'McNeal1976';
vs.butenko_signalType              = 'Train';
vs.butenko_biphasic                = 0;
vs.butenko_axonLength              = 20 * ones(20, 1);
vs.butenko_fiberDiameter           = 10 * ones(20, 1);

% --- Tissue / electrode / conductivity ----------------------------------
vs.butenko_segmAlg                 = 'SPM';
vs.butenko_cond_model              = 'ColeCole4';   % <-- real dispersive GM physics
vs.butenko_encapsulation           = 'None';
vs.butenko_removeElectrode         = 1;
vs.butenko_tensorData              = [];
vs.butenko_AdaptiveRef             = 0;
vs.butenko_adaptive_ethresh        = 0;

options.prefs.machine.vatsettings  = vs;
end
