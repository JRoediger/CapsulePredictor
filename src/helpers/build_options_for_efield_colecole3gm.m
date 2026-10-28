function options = build_options_for_efield_colecole3gm(patientDir)
% BUILD_OPTIONS_FOR_EFIELD_COLECOLE3GM  Same as
% build_options_for_efield_colecole4gm.m but with cond_model='ColeCole3'
% instead of 'ColeCole4'. See that function for full documentation.
%
% ColeCole3 (ossdbs/dielectric_model/colecole3.py) drops ColeCole4's 4th
% (lowest-frequency) dispersion term and recalibrates the static (DC)
% conductivity upward to compensate (Zimmermann & van Rienen 2021). At the
% pipeline's 10 kHz field-export frequency, Gray Matter conductivity is
% 0.2588 S/m (ColeCole3) vs 0.1149 S/m (ColeCole4) -- about 2.25x higher.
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

vs.butenko_calcPAM                 = 0;
vs.butenko_calcVAT                 = 1;
vs.butenko_connectome              = 'Multi-Tract: PLIC_Sahin2026';  % unused when calcPAM=0
vs.butenko_intersectStatus         = 'damaged';
vs.butenko_prob_PAM                = 0;
vs.butenko_probabilistic_parameter = 'Fiber Diameter';
vs.butenko_parameter_limits        = [2.0 10.0];
vs.butenko_N_samples               = 1;
vs.butenko_sampling_distribution   = 'Equidistant';

vs.butenko_axonModel               = 'McNeal1976';
vs.butenko_signalType              = 'Train';
vs.butenko_biphasic                = 0;
vs.butenko_axonLength              = 20 * ones(20, 1);
vs.butenko_fiberDiameter           = 10 * ones(20, 1);

vs.butenko_segmAlg                 = 'SPM';
vs.butenko_cond_model              = 'ColeCole3';   % <-- only difference vs colecole4gm
vs.butenko_encapsulation           = 'None';
vs.butenko_removeElectrode         = 1;
vs.butenko_tensorData              = [];
vs.butenko_AdaptiveRef             = 0;
vs.butenko_adaptive_ethresh        = 0;

options.prefs.machine.vatsettings  = vs;
end
