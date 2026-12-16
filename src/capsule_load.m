function M = capsule_load(key, patientDir, side, library, varargin)
% CAPSULE_LOAD  Everything capsule_prob needs for one model and one patient hemisphere, as plain data.
%
%   M = capsule_load(key, patientDir, side)                % library found in the patient folder
%   M = capsule_load(key, patientDir, side, library)       % library files given (StimFit)
%   M = capsule_load(..., 'CacheFile', f)                  % basis cache file (StimFit: next to its library)
%
%   key         one of capsule_models(), e.g. 'logfield_postop'
%   patientDir  Lead-DBS BIDS subject derivative folder
%   side        'left' | 'right'
%   library     [] (search <patientDir>/StimFit, stimfit_library_paths: refactored layout first, then
%               legacy) or a struct with gridFile, templateFiles (1 x K cell, contact order) and
%               simAmp_mA (the amplitude the templates were simulated at)
%
% M is plain data (no handles, no objects; ~20 MB), safe to capture in a function handle and to
% send to parfor workers:
%   key, family, label, side, numContacts, model (compact model struct), modelFile, modelSha256,
%   basis (fastfield_basis: per-contact fields at the PLIC fibre nodes), basisKey, basisFile,
%   library, reference_mA, version
%
% Steps: the model reference_data/models/<key>.mat; the PLIC warped to the patient's native space
% (warp_plic_segments_to_native, cached in the patient folder; the warp the models were trained
% with); the fastfield basis from the library (about a minute once, then served from the cache:
% by default the GUI's file <patient>/stimulations/predictions/MotorContractions_Roediger2026/
% capsule_cache/fastfield_basis_<lh|rh>_<key>.mat, or the given 'CacheFile', rebuilt when the
% library or the fibre nodes change). No OSS-DBS, no Lead-DBS options; Lead-DBS's normalisation
% functions only when the PLIC warp is not cached yet.
%
% A library whose StimFit side stamps name another patient or side, or whose template maxima lie more
% than 0.5 mm from the contacts of the patient's current reconstruction, raises
% capsule_load:libraryMismatch (fastfield_library_check; M.libraryCheck holds the distances).
%
% The models were trained on 8-contact directional leads; another contact count gives the
% warning capsule_load:leadType.
%
% See also capsule_prob, capsule_models.
if nargin < 4, library = []; end
p = inputParser;
p.addParameter('CacheFile', '', @(x) ischar(x) || isstring(x));
p.parse(varargin{:});
cacheFile = char(p.Results.CacheFile);

key = lower(char(string(key)));
models = capsule_models();
if ~any(strcmp({models.key}, key))
    error('capsule_load:unknownModel', 'Unknown side-effect model "%s". Available: %s.', key, strjoin({models.key}, ', '));
end
fs = stimtable_featuresets(key);
side = lower(char(string(side)));
assert(any(strcmp(side, {'left', 'right'})), 'capsule_load:side', 'side must be ''left'' or ''right''.');
assert(isfolder(patientDir), 'capsule_load:patientDir', 'Patient folder not found: %s', patientDir);

% library
if isempty(library)
    L = stimfit_library_paths(patientDir, side, fs.conductor, []);
else
    for f = {'gridFile', 'templateFiles', 'simAmp_mA'}
        assert(isfield(library, f{1}), 'capsule_load:library', 'library needs the field %s.', f{1});
    end
    L = struct('layout', 'given', 'side', side, 'gridFile', char(library.gridFile), ...
        'templateFiles', {cellstr(library.templateFiles)}, 'simAmp_mA', double(library.simAmp_mA));
    files = [{L.gridFile}, L.templateFiles];
    L.missing = files(~cellfun(@isfile, files)); L.complete = isempty(L.missing);
end
if ~L.complete
    error('capsule_load:noLibrary', 'StimFit E-field library incomplete for the %s side of %s (missing: %s).', ...
        side, patientDir, strjoin(L.missing, ', '));
end
K = numel(L.templateFiles);
if K ~= 8
    warning('capsule_load:leadType', ['Model %s was trained on 8-contact directional leads; this lead has %d ' ...
        'contacts. Its predictions are an extrapolation.'], key, K);
end

% model
root = fileparts(fileparts(mfilename('fullpath')));
modelFile = fullfile(root, 'reference_data', 'models', [key '.mat']);
assert(isfile(modelFile), 'capsule_load:noModel', 'Model file not found: %s', modelFile);
model = load(modelFile);

% fibres and basis
segs = warp_plic_segments_to_native(patientDir, side);
if isempty(cacheFile)
    tag = 'rh'; if strcmp(side, 'left'), tag = 'lh'; end
    B = fastfield_basis(L, segs, 'CacheDir', fullfile(patientDir, 'stimulations', 'predictions', ...
        'MotorContractions_Roediger2026', 'capsule_cache'), 'Tag', tag);
else
    B = fastfield_basis(L, segs, 'CacheFile', cacheFile);
end

% library check (fastfield_library_check), as on the GUI path: StimFit's side stamps and, with a
% reconstruction in the patient folder, every template's field maximum within 0.5 mm of its own contact
chkCtx = struct('side', side, 'sideIdx', 1 + strcmp(side, 'left'), 'reco', []);
rf = dir(fullfile(patientDir, 'reconstruction', '*_desc-reconstruction.mat'));
if ~isempty(rf), r = load(fullfile(rf(1).folder, rf(1).name), 'reco'); chkCtx.reco = r.reco; end
chk = fastfield_library_check(B, chkCtx, patientDir);
if ~chk.ok
    error('capsule_load:libraryMismatch', '%s', chk.message);
end

M = struct('key', key, 'family', fs.family, 'label', fs.label, 'side', side, 'numContacts', K, ...
    'model', model, 'modelFile', modelFile, 'modelSha256', local_sha256(modelFile), ...
    'basis', rmfield(B, {'file', 'cached', 'runtime_s'}), 'basisKey', B.key, 'basisFile', B.file, ...
    'library', L, 'libraryCheck', chk, 'reference_mA', 1.0, 'version', capsule_version());
end


function h = local_sha256(file)
md = java.security.MessageDigest.getInstance('SHA-256');
fid = fopen(file, 'r'); bytes = fread(fid, inf, '*uint8'); fclose(fid);
md.update(bytes);
h = lower(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2)', 1, []));
end
