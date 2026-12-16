function [prob, ciLow, ciUp, feat, info] = run_capsule_pipeline(row, stimLabel, patientDir, featureSet, model, ctx, verbose)
% RUN_CAPSULE_PIPELINE  End-to-end pipeline for a single StimTable row.
%
%   [prob, ciLow, ciUp, feat, info] = run_capsule_pipeline(row, stimLabel, ...
%                                      patientDir, featureSet, model, ctx, verbose)
%
% Dispatches to the feature engine of the requested feature set (interface
% contract in FINALIZATION_PLAN.md), then applies the matching compact
% model with predict_capsule. Three steps:
%   [1/3] patient context  (prepare_patient_context, reused across rows)
%   [2/3] features         compute_feature_<set>(...) -> 1x10, Seg_I..Seg_X
%   [3/3] prediction       predict_capsule(feat, amplitude, model)
%
% Inputs
%   row         one StimTable row (table row or struct) with Hemisphere,
%               Amplitude_mA, PulseWidth_us, IPG, c1..cK
%   stimLabel   per-row label; OSS-DBS output goes to
%               <patient>/stimulations/native/<stimLabel>/
%   patientDir  Lead-DBS BIDS subject derivative folder
%   featureSet  a registry key (stimtable_featuresets): 'pam', 'vta', 'efield',
%               'distance', 'vta_postop', 'efield_postop', 'logfield_postop'
%   model       [] to load reference_data/models/<featureSet>.mat (cached per
%               session; its SHA-256 goes into the provenance), or a model
%               struct already loaded by the caller
%   ctx         [] to build the context for this patient/side, or the ctx
%               returned in info.ctx by a previous call (saves the reload)
%   verbose     true: let OSS-DBS/Lead-DBS log to the Command Window;
%               false (default): capture the engine output with evalc
%
% Outputs
%   prob, ciLow, ciUp  marginalised probability and 95 % CI (scalars); NaN
%                      when the engine declined the row (info.notApplicable)
%   feat               1x10 feature vector in natural segment order
%   info               struct: provenance fields (stimtable_provenance),
%                      featureSet,
%                      stimLabel, modelFile, ctx (reuse it for the next row
%                      of the same hemisphere: prepare_patient_context loads
%                      the reconstruction and warps the PLIC, so it is
%                      called once per hemisphere, not per row),
%                      notApplicable, reason, predict (predict_capsule info)
%
% The E-field engines cache the OSS-DBS solve per contact configuration
% under <patient>/stimulations/predictions/MotorContractions_Roediger2026/
% capsule_cache/, so rows differing only in amplitude share one
% solve; the runtime hint applies to the first row of a configuration.
% Models that run no OSS-DBS (fastfield, distance) get a light context
% (prepare_patient_context): no OSS-DBS options, environment or connectome.
% StimFit does not call this function; it uses capsule_load / capsule_prob.

if nargin < 5, model = [];   end
if nargin < 6, ctx = [];     end
if nargin < 7 || isempty(verbose), verbose = false; end

fs = stimtable_featuresets(featureSet);

if istable(row)
    side = lower(char(string(row.Hemisphere(1))));
else
    side = lower(char(string(row.Hemisphere)));
end
assert(any(strcmp(side, {'left','right'})), ...
    'run_capsule_pipeline:side', 'Hemisphere must be ''left'' or ''right''.');
amp = double(row.Amplitude_mA);

% ---- model -----------------------------------------------------------
[model, modelFile, modelHash] = resolve_model(model, fs);

% ---- [1/3] context ---------------------------------------------------
fprintf('   [1/3] Patient context (%s, %s side)...\n', fs.key, side);
% The conductor is a property of the model (registry). The optional StimTable column
% 'Conductor' may still override it for the published SPM models (experimental runs,
% e.g. the Part C diagnostics); a model that declares another conductor always wins.
conductor = fs.conductor; if strcmp(conductor, 'none'), conductor = 'spm'; end
if (istable(row) && any(strcmp(row.Properties.VariableNames, 'Conductor'))) || (isstruct(row) && isfield(row, 'Conductor'))
    c = char(string(row.Conductor(1)));
    if ~isempty(c) && ~strcmpi(c, '<missing>') && ~strcmpi(c, conductor)
        if strcmp(fs.conductor, 'spm') && fs.published
            conductor = lower(c);
        else
            warning('run_capsule_pipeline:conductor', 'Row asks for conductor "%s" but model %s is a %s model; using %s.', c, fs.key, fs.conductor, conductor);
        end
    end
end
if isempty(ctx) || ~isstruct(ctx) || ~isfield(ctx, 'side') || ~strcmp(ctx.side, side) ...
        || ~isfield(ctx, 'conductor') || ~strcmp(ctx.conductor, conductor) ...
        || (fs.needsOSS && isfield(ctx, 'light') && ctx.light)
    ctx = prepare_patient_context(patientDir, side, false, conductor, ~fs.needsOSS);
    ctx.side = side;
end
ctx.verbose = verbose;
envPath = '';
if fs.needsOSS
    % Pinned OSS-DBS environment shared with StimFit; passed in memory only,
    % Lead-DBS's own preferences are never touched. ea_prepare_ossdbs tests
    % use_wsl and oss_bin_path BEFORE ext_oss_env, so both are overridden in
    % memory as well, otherwise a user with WSL configured would
    % never reach the pinned environment.
    envPath     = ensure_capsule_ossdbs_env();
    ctx.envPath = envPath;
    if isfield(ctx, 'options')
        ctx.options.prefs.ext_oss_env  = envPath;
        ctx.options.prefs.use_wsl      = false;
        ctx.options.prefs.oss_bin_path = 'None';
    end
end
ossRunFolder = fullfile(patientDir, 'stimulations', 'native', stimLabel);

% ---- [2/3] features --------------------------------------------------
fprintf('   [2/3] Features: %s (%s)...\n', fs.label, fs.runtimeHint);
t0 = tic;
lastwarn('');   % so a "not applicable" reason below is the engine's own warning
if fs.takesStimLabel
    engineCall = @() fs.engine(row, stimLabel, patientDir, ctx);
else
    engineCall = @() fs.engine(row, patientDir, ctx);
end
if verbose || ~fs.needsOSS
    feat = engineCall();
else
    [~, feat] = evalc('engineCall()');
end
featMin = toc(t0) / 60;
fprintf('         features done in %.1f min.\n', featMin);

feat = double(feat(:)');
assert(numel(feat) == 10 && ~any(isinf(feat)), ...
    'run_capsule_pipeline:badfeat', ...
    'Feature engine %s returned %d values (expected 10 values, none infinite).', ...
    func2str(fs.engine), numel(feat));

info            = stimtable_provenance(fs.key, modelFile, envPath, ossRunFolder, featMin, modelHash);
if strcmp(fs.representation, 'fastfield')
    % *_postop rows run no simulation of their own: EnvVersion names the StimFit library that
    % supplied the fields (model id or legacy layout, date of its newest template).
    info.EnvVersion = local_library_stamp(patientDir, side, conductor, ctx);
end
info.featureSet = fs.key;
info.stimLabel  = stimLabel;
info.modelFile  = modelFile;
info.ctx        = ctx;
info.notApplicable = false;
info.reason     = '';

% ---- [3/3] prediction ------------------------------------------------
% An engine may decline a row by returning NaN with a named warning (e.g.
% compute_feature_distance for more than one active contact or an anodic
% contact). Such a row is "not applicable", not an error: outputs stay NaN,
% provenance is stamped, the batch continues.
if any(isnan(feat))
    [reason, wid] = lastwarn();
    if isempty(reason), reason = 'feature engine returned NaN'; end
    fprintf('   [3/3] Not applicable for the %s feature set (%s%s).\n', fs.key, reason, iif(~isempty(wid), [' / ' wid], ''));
    prob = NaN; ciLow = NaN; ciUp = NaN;
    info.notApplicable = true;
    info.reason   = reason;
    info.predict  = struct();
    return
end

fprintf('   [3/3] Marginalised GLME prediction + 95%% CI...\n');
% pinfo (predict_capsule): eta, se, eta_ci, re_var, pca_scores, feature_set,
% ci_quantile, df. Kept in info.predict for callers; not written to the
% StimTable (decision 28 Oct: keep the table simple).
[prob, ciLow, ciUp, pinfo] = predict_capsule(feat, amp, model);
info.predict = pinfo;
end


function s = local_library_stamp(patientDir, side, conductor, ctx)
% 'StimFit library <model id | legacy layout>, <yyyy-mm-dd>' for the StimTable's EnvVersion column.
s = "StimFit library (unknown)";
try
    opts = struct(); if isfield(ctx, 'stimfit'), opts = ctx.stimfit; end
    L = stimfit_library_paths(patientDir, side, conductor, ctx.numContacts, opts);
    t = 0;
    for k = 1:numel(L.templateFiles), d = dir(L.templateFiles{k}); if isscalar(d), t = max(t, d.datenum); end, end
    id = L.modelId; if isempty(id), id = 'legacy layout'; end
    s = string(sprintf('StimFit library %s, %s', id, datestr(t, 'yyyy-mm-dd')));
catch
end
end


function out = iif(cond, a, b)
if cond, out = a; else, out = b; end
end


function [model, modelFile, modelHash] = resolve_model(model, fs)
% Load reference_data/models/<fs.key>.mat once per session (persistent cache)
% and hash the file; a model struct passed by the caller is used as is.
key = fs.key;
persistent CACHE
if isempty(CACHE), CACHE = containers.Map(); end

if isstruct(model) && ~isempty(fieldnames(model))
    modelFile = '';
    if isfield(model, 'model_hash')
        modelHash = model.model_hash;
    else
        modelHash = 'n/a (model struct supplied by caller)';
    end
elseif isempty(model) || ischar(model) || isstring(model)
    if isempty(model)
        repoRoot  = fileparts(fileparts(fileparts(mfilename('fullpath'))));
        modelFile = fullfile(repoRoot, 'reference_data', 'models', [key '.mat']);
    else
        modelFile = char(model);
    end
    assert(isfile(modelFile), 'run_capsule_pipeline:nomodel', ...
        'Model file not found: %s', modelFile);
    if isKey(CACHE, modelFile)
        c = CACHE(modelFile);
    else
        c.model = load(modelFile);
        c.hash  = file_sha256(modelFile);
        CACHE(modelFile) = c;
    end
    model = c.model; modelHash = c.hash;
else
    error('run_capsule_pipeline:model', 'model must be [], a file name or a struct.');
end

% The model file declares its feature family (feature_set) and, for registry models
% beyond the published four, its registry name (model_name); both must match.
if isfield(model, 'feature_set') && ~strcmpi(char(string(model.feature_set)), fs.family)
    warning('run_capsule_pipeline:modelmismatch', ...
        'Model file declares feature family "%s" but model %s (family %s) was requested.', ...
        char(string(model.feature_set)), key, fs.family);
end
if isfield(model, 'model_name') && ~strcmpi(char(string(model.model_name)), key)
    warning('run_capsule_pipeline:modelmismatch', ...
        'Model file declares registry name "%s" but "%s" was requested.', char(string(model.model_name)), key);
end
end


function h = file_sha256(fname)
% First 16 hex characters of the SHA-256 of the model file (enough to tell
% model versions apart; the full digest is in docs/VALIDATION.md).
try
    md = java.security.MessageDigest.getInstance('SHA-256');
    fid = fopen(fname, 'r'); bytes = fread(fid, inf, '*uint8'); fclose(fid);
    md.update(bytes);
    d = typecast(md.digest(), 'uint8');
    h = lower(reshape(dec2hex(d, 2)', 1, []));
    h = h(1:16);
catch
    h = 'unavailable';
end
end
