function L = stimfit_library_paths(patientDir, side, conductor, numContacts, opts)
% STIMFIT_LIBRARY_PATHS  Where a patient's StimFit E-field library lives and what it holds.
%
%   L = stimfit_library_paths(patientDir, side, conductor, numContacts)
%   L = stimfit_library_paths(patientDir, side, conductor, [])      % contact count from the files
%   L = stimfit_library_paths(..., opts)   % opts.emodel, opts.simAmp_mA, opts.modelId override
%
% StimFit (generate_EF_in_native_ossdbs.m, warpmodeltonative.m) writes, per patient, in one of two
% layouts (StimFit's sf.io.layout; stimfit_migrate_layout moves the legacy one):
%   refactored  <patientDir>/StimFit/cache/<model id>/native/grid_native_<side>.mat
%               <patientDir>/StimFit/cache/<model id>/native/<emodel>/c%02d_a%02d_efield_<side>.mat
%   legacy      <patientDir>/StimFit/native/grid_native_<side>.mat
%               <patientDir>/StimFit/native/<emodel>/c%02d_a%02d_efield_<side>.mat
% one template per contact: eg_4D [Tdim x Tdim x Tdim x 3] V/m at simAmp, on the StimFit grid
% warped to native space. The refactored layout is searched first; more than one model id holding
% the e-model is an error naming them (choose with opts.modelId). The e-model name encodes the
% conductor the library was simulated with; the mapping below is the one agreed for the StimFit
% integration (2026-10-29). simAmp is the amplitude the templates were simulated at (StimFit v2
% model: 5 mA); templates are divided by it to get 1 mA fields.
%
% Returns L with: layout ('refactored' | 'legacy' | 'none'), modelId, dir, gridFile, templateFiles
% (1 x numContacts), emodel, simAmp_mA, side, complete (all files present), missing (cellstr of
% absent files; with no library at all, the legacy paths).
if nargin < 4, numContacts = []; end
if nargin < 5, opts = struct(); end
side = lower(char(string(side)));
switch lower(char(string(conductor)))
    case 'spm',         emodel = 'elmov_mA_Heterogeneous_ColeCole4';
    case 'homogeneous', emodel = 'elmov_mA_Homogeneous_ColeCole4GM';     % reserved: StimFit has no homogeneous e-model yet
    otherwise, error('stimfit_library_paths:conductor', 'No StimFit e-model for conductor "%s".', conductor);
end
if isfield(opts, 'emodel') && ~isempty(opts.emodel), emodel = char(opts.emodel); end
simAmp = 5; if isfield(opts, 'simAmp_mA') && ~isempty(opts.simAmp_mA), simAmp = double(opts.simAmp_mA); end
root = fullfile(patientDir, 'StimFit');

% refactored layout first: StimFit/cache/<model id>/native/<emodel>/
layout = 'none'; modelId = ''; spaceDir = fullfile(root, 'native');
if isfield(opts, 'modelId') && ~isempty(opts.modelId)
    ids = {char(opts.modelId)};
else
    d = dir(fullfile(root, 'cache')); d = d([d.isdir] & ~startsWith({d.name}, '.'));
    ids = {d.name};
end
ids = ids(cellfun(@(id) isfolder(fullfile(root, 'cache', id, 'native', emodel)), ids));
if numel(ids) > 1
    error('stimfit_library_paths:ambiguous', ...
        'Several StimFit model ids hold a %s library for %s: %s. Choose one with opts.modelId.', emodel, patientDir, strjoin(ids, ', '));
elseif isscalar(ids)
    layout = 'refactored'; modelId = ids{1}; spaceDir = fullfile(root, 'cache', modelId, 'native');
elseif isfolder(fullfile(root, 'native', emodel))
    layout = 'legacy';
end

L = struct();
L.layout     = layout;
L.modelId    = modelId;
L.side       = side;
L.emodel     = emodel;
L.simAmp_mA  = simAmp;
L.dir        = fullfile(spaceDir, emodel);
L.gridFile   = fullfile(spaceDir, ['grid_native_' side '.mat']);
fmt = sprintf('c%%02d_a%02d_efield_%s.mat', round(simAmp * 10), side);
if isempty(numContacts)
    f = dir(fullfile(L.dir, sprintf('c*_a%02d_efield_%s.mat', round(simAmp * 10), side)));
    k = sort(str2double(regexprep({f.name}, '^c(\d+)_.*$', '$1')));
    numContacts = 0; if ~isempty(k), numContacts = max(k); end      % a gap shows up in L.missing
end
L.templateFiles = arrayfun(@(k) fullfile(L.dir, sprintf(fmt, k)), 1:numContacts, 'UniformOutput', false);
all_ = [{L.gridFile}, L.templateFiles];
L.missing  = all_(~cellfun(@isfile, all_));
L.complete = isempty(L.missing) && numContacts > 0;
if numContacts == 0, L.missing = [L.missing, {fullfile(L.dir, sprintf(fmt, 1))}]; end
end
