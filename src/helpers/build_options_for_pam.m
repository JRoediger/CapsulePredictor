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

vs = options.prefs.machine.vatsettings;
vs.butenko_calcPAM                 = 1;
vs.butenko_calcVAT                 = 0;
vs.butenko_connectome              = 'Multi-Tract: PLIC_Sahin2026';
vs.butenko_axonModel               = 'McNeal1976';
vs.butenko_signalType              = 'Train';
vs.butenko_intersectStatus         = 'damaged';
vs.butenko_prob_PAM                = 1;
vs.butenko_probabilistic_parameter = 'Fiber Diameter';
vs.butenko_parameter_limits        = [2.0 10.0];
vs.butenko_N_samples               = 9;
vs.butenko_sampling_distribution   = 'Equidistant';
% PLIC_Sahin2026: 10 segments x 2 sides = 20 tracts. Training-time defaults
% were 20 mm axon length and 10 um fiberDiameter (latter is overwritten per
% sample by ea_updatePAM_parameter when prob_PAM is on).
vs.butenko_axonLength    = 20 * ones(20, 1);
vs.butenko_fiberDiameter = 10 * ones(20, 1);
options.prefs.machine.vatsettings = vs;
end
