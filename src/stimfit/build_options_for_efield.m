function options = build_options_for_efield(patientDir)
% BUILD_OPTIONS_FOR_EFIELD  Headless options struct for OSS-DBS E-field-only
% export with homogeneous ('Constant') tissue conductivity.
%
% Same electrode/axon/segmentation configuration as build_options_for_pam.m
% (training-time defaults), except:
%   - butenko_calcPAM = 0   (no pathway/axon activation modeling needed)
%   - butenko_calcVAT = 1   (export E-field + VAT NIfTIs)
%   - butenko_cond_model = 'Homogeneous' (-> 'Constant' material model in
%     ea_prepare_ossdbs.m, replacing the default frequency-dependent
%     'ColeCole4' tissue segmentation)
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

% Skip the MNI-space field transform (ea_get_MNI_field_from_csv, ~20 s/run
% dominated by the ANTs inverse-warp of the field points). Only takes
% effect when tools/vendor_overrides/ (a shadow copy of Lead-DBS's
% ea_convert_ossdbs_VTAs.m gated on this flag) is prepended to the MATLAB
% path -- see run_efield_batch_homog.m. No effect on the installed
% Lead-DBS copy or on any other caller.
options.skipMNIExport = true;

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
vs.butenko_cond_model              = 'Homogeneous';   % <-- the key change
vs.butenko_encapsulation           = 'None';
vs.butenko_removeElectrode         = 1;
vs.butenko_tensorData              = [];
vs.butenko_AdaptiveRef             = 0;
vs.butenko_adaptive_ethresh        = 0;

options.prefs.machine.vatsettings  = vs;
end
