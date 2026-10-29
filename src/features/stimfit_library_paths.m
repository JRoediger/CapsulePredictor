function L = stimfit_library_paths(patientDir, side, conductor, numContacts, opts)
% STIMFIT_LIBRARY_PATHS  Where a patient's StimFit E-field library lives and what it holds.
%
%   L = stimfit_library_paths(patientDir, side, conductor, numContacts)
%   L = stimfit_library_paths(..., opts)   % opts.emodel, opts.simAmp_mA override the defaults
%
% StimFit (generate_EF_in_native_ossdbs.m, warpmodeltonative.m) writes, per patient:
%   <patientDir>/StimFit/native/grid_native_<side>.mat                  the StimFit grid warped to native
%   <patientDir>/StimFit/native/<emodel>/c%02d_a%02d_efield_<side>.mat  one template per contact: eg_4D
%                                                                       [Tdim x Tdim x Tdim x 3] V/m at simAmp
% The e-model name encodes the conductor the library was simulated with; the mapping below is
% the one agreed for the StimFit integration (2026-10-29). simAmp is the amplitude the templates
% were simulated at (StimFit v2 model: 5 mA); templates are divided by it to get 1 mA fields.
%
% Returns L with: dir, gridFile, templateFiles (1 x numContacts), emodel, simAmp_mA, side,
% complete (all files present), missing (cellstr of absent files).
if nargin < 5, opts = struct(); end
side = lower(char(string(side)));
switch lower(char(string(conductor)))
    case 'spm',         emodel = 'elmov_mA_Heterogeneous_ColeCole4';
    case 'homogeneous', emodel = 'elmov_mA_Homogeneous_ColeCole4GM';     % reserved: StimFit has no homogeneous e-model yet
    otherwise, error('stimfit_library_paths:conductor', 'No StimFit e-model for conductor "%s".', conductor);
end
if isfield(opts, 'emodel') && ~isempty(opts.emodel), emodel = char(opts.emodel); end
simAmp = 5; if isfield(opts, 'simAmp_mA') && ~isempty(opts.simAmp_mA), simAmp = double(opts.simAmp_mA); end
L = struct();
L.side       = side;
L.emodel     = emodel;
L.simAmp_mA  = simAmp;
L.dir        = fullfile(patientDir, 'StimFit', 'native', emodel);
L.gridFile   = fullfile(patientDir, 'StimFit', 'native', ['grid_native_' side '.mat']);
L.templateFiles = arrayfun(@(k) fullfile(L.dir, sprintf('c%02d_a%02d_efield_%s.mat', k, round(simAmp * 10), side)), 1:numContacts, 'UniformOutput', false);
all_ = [{L.gridFile}, L.templateFiles];
L.missing  = all_(~cellfun(@isfile, all_));
L.complete = isempty(L.missing);
end
