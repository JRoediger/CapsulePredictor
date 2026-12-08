function result = capsulePredictor_selftest(level, patientDir, varargin)
% CAPSULEPREDICTOR_SELFTEST  Install self-test with two levels.
%
%   capsulePredictor_selftest                    == 'quick'
%   capsulePredictor_selftest('quick')           seconds, no patient data:
%       1. Lead-DBS compatibility (static), 2. pinned environment present and at the pins,
%       3. feature aggregation against stored golden vectors (synthetic OSS-DBS JSONs written to tempdir),
%       4. apply layer against the golden rows embedded in each model file (bit-level, 1e-10).
%   capsulePredictor_selftest('full', patientDir)   ~30 min, needs a Lead-DBS BIDS subject folder:
%       quick +  5. dynamic ext_oss_env hook (ea_prepare_ossdbs returns our env),
%                6. end-to-end rows per feature set (pam, vta, efield, distance) through the same
%                   functions the GUI uses. If tests/selftest_expected/<fingerprint>.json exists for
%                   this patient, outputs are compared with tolerances; otherwise invariants are checked
%                   and a candidate expected file is written to tempdir for the maintainer to promote.
%                7. superposition (fastfield models, patient with a StimFit library): the basis
%                   against a direct solve of a fractionated configuration in the same representation.
%                8. stimfit_api (same condition): capsule_load / capsule_prob against the GUI path,
%                   bit for bit, and the cost of one evaluation and of a monopolar review.
%   ... = capsulePredictor_selftest(..., 'FeatureSets', {'pam','distance'}, 'Keep', true, 'Throw', false, 'Side', 'left')
%
% result: struct with .ok, .level, .checks (table name/status/detail/seconds), .report (compat report),
%         .expected_candidate (path, full level without stored expectations only)
%
% Guarantees: the quick level writes only to tempdir. The full level writes OSS-DBS runs into
% <patient>/stimulations/native/CapsulePredictor_selftest_<timestamp>/ (deleted afterwards unless
% 'Keep') and never touches the patient's StimTable.mat or any Lead-DBS preference.

if nargin < 1 || isempty(level), level = 'quick'; end
if nargin < 2, patientDir = ''; end
% quick level with name-value options only: capsulePredictor_selftest('quick', 'Throw', false)
if ischar(patientDir) && any(strcmpi(patientDir, {'FeatureSets', 'Keep', 'Throw', 'Side'}))
    varargin = [{patientDir}, varargin];
    patientDir = '';
end
level = lower(level);
assert(any(strcmp(level, {'quick', 'full'})), 'level must be ''quick'' or ''full''');
if strcmp(level, 'full')
    assert(~isempty(patientDir) && isfolder(patientDir), 'full level needs an existing patient folder');
end
p = inputParser;
p.addParameter('FeatureSets', {'pam', 'vta', 'efield', 'distance'}, @iscellstr);
p.addParameter('Keep', false, @islogical);
p.addParameter('Throw', true, @islogical);
p.addParameter('Side', '', @(x) ischar(x) && any(strcmpi(x, {'', 'left', 'right'})));   % full level: hemisphere of the e2e rows (default: first with a reconstruction)
p.parse(varargin{:});
o = p.Results;

root = fileparts(mfilename('fullpath'));
expectedDir = fullfile(root, 'tests', 'selftest_expected');
C = {};   % name, status, detail, seconds

fprintf('\n=== CapsulePredictor %s self-test (%s) ===\n', capsule_version(), level);

%% 1 compat --------------------------------------------------------------
t = tic;
try
    rep = check_leaddbs_compat('Quiet', true);
    if rep.ok
        C(end+1, :) = {'leaddbs_compat', 'pass', sprintf('%d warning(s); Lead-DBS %s %s', rep.nwarn, rep.leaddbs_version, rep.leaddbs_commit(1:min(9, end))), toc(t)};
    else
        bad = rep.checks(strcmp(rep.checks.status, 'fail'), :);
        C(end+1, :) = {'leaddbs_compat', 'fail', strjoin(strcat(bad.name, ': ', bad.detail), '; '), toc(t)};
    end
catch ME
    rep = [];
    C(end+1, :) = {'leaddbs_compat', 'fail', ME.message, toc(t)};
end

%% 2 environment --------------------------------------------------------
t = tic;
envPath = '';
try
    envPath = ensure_capsule_ossdbs_env('check', 'Force', true);
    info = capsule_env_info('EnvPath', envPath);
    C(end+1, :) = {'environment', 'pass', info.EnvVersion, toc(t)};
catch ME
    C(end+1, :) = {'environment', 'fail', strrep(ME.message, newline, ' '), toc(t)};
end

%% 3 feature aggregation golden ------------------------------------------
t = tic;
try
    g = jsondecode(fileread(fullfile(expectedDir, 'quick_golden.json')));
    tmp = fullfile(tempdir, ['capsule_selftest_', char(java.util.UUID.randomUUID)]);
    mkdir(tmp);
    cleanupTmp = onCleanup(@() rmdir(tmp, 's'));
    romans = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};
    for k = 1:10
        for s = 1:9
            j = struct('percent_activated', g.percent_activated(s, k), 'percent_damaged', g.percent_damaged(k));
            fid = fopen(fullfile(tmp, sprintf('Pathway_status_Seg_%s_right_%d.json', romans{k}, s)), 'w');
            fprintf(fid, '%s', jsonencode(j)); fclose(fid);
        end
    end
    wPAM = extract_plic_activations(tmp, 'rh');
    err = max(abs(wPAM(:) - g.expected_wPAM(:)));
    % apply_diameter_weighting invariants: weights sum to one, constant input stays constant
    w1 = apply_diameter_weighting(ones(9, 10) * 37, 2:10);
    if err <= g.tol && max(abs(w1 - 37)) < 1e-12
        C(end+1, :) = {'feature_aggregation', 'pass', sprintf('max |dwPAM| = %.2e', err), toc(t)};
    else
        C(end+1, :) = {'feature_aggregation', 'fail', sprintf('max |dwPAM| = %.2e (tol %.1e)', err, g.tol), toc(t)};
    end
catch ME
    C(end+1, :) = {'feature_aggregation', 'fail', ME.message, toc(t)};
end

%% 4 apply layer golden rows ---------------------------------------------
t = tic;
models = dir(fullfile(root, 'reference_data', 'models', '*.mat'));
if isempty(models)
    C(end+1, :) = {'apply_layer', 'skip', 'reference_data/models/*.mat not present', toc(t)};
end
for m = 1:numel(models)
    name = erase(models(m).name, '.mat');
    try
        model = load(fullfile(models(m).folder, models(m).name));
        if ~isfield(model, 'golden') || isempty(model.golden)
            C(end+1, :) = {['apply_layer:', name], 'skip', 'no golden rows in the model file', toc(t)}; %#ok<AGROW>
            continue
        end
        worst = 0;
        for r = 1:numel(model.golden)
            gr = model.golden(r);
            [prob, lo, up] = predict_capsule(gr.feat, gr.amplitude, model);
            worst = max([worst, abs(prob - gr.prob), abs(lo - gr.ci_low), abs(up - gr.ci_up)]);
        end
        if worst <= 1e-10
            C(end+1, :) = {['apply_layer:', name], 'pass', sprintf('%d rows, max |dp| = %.1e', numel(model.golden), worst), toc(t)}; %#ok<AGROW>
        else
            C(end+1, :) = {['apply_layer:', name], 'fail', sprintf('max |dp| = %.2e > 1e-10', worst), toc(t)}; %#ok<AGROW>
        end
    catch ME
        C(end+1, :) = {['apply_layer:', name], 'fail', ME.message, toc(t)}; %#ok<AGROW>
    end
end

result.expected_candidate = '';

%% full level ------------------------------------------------------------
if strcmp(level, 'full') && ~isempty(envPath)
    % 5 dynamic hook + electrode
    t = tic;
    try
        rep = check_leaddbs_compat('PatientDir', patientDir, 'EnvPath', envPath, 'Quiet', true);
        dyn = rep.checks(ismember(rep.checks.name, {'ext_oss_env_hook_dynamic', 'electrode_model'}), :);
        if all(strcmp(dyn.status, 'pass'))
            C(end+1, :) = {'ext_oss_env_hook_dynamic', 'pass', strjoin(dyn.detail', '; '), toc(t)};
        else
            C(end+1, :) = {'ext_oss_env_hook_dynamic', 'fail', strjoin(dyn.detail', '; '), toc(t)};
        end
    catch ME
        C(end+1, :) = {'ext_oss_env_hook_dynamic', 'fail', ME.message, toc(t)};
    end

    % 6 end-to-end rows
    fp = patient_fingerprint(patientDir);
    expFile = fullfile(expectedDir, [fp, '.json']);
    haveExpected = isfile(expFile);
    if haveExpected
        E = jsondecode(fileread(expFile));
        rows = E.rows;
        rows = rows(ismember({rows.featureset}, o.FeatureSets));   % 'FeatureSets' also narrows stored rows
        fprintf('Stored expectations found for %s (%s): %d of %d rows selected.\n', fp, E.created, numel(rows), numel(E.rows));
        % requested feature sets without stored rows (e.g. models added after the file was
        % frozen) run with invariants only and are reported as such
        extra = default_rows(patientDir, setdiff(o.FeatureSets, unique({E.rows.featureset})), o.Side);
        if ~isempty(extra)
            fprintf('No stored expectations for %s: invariants only.\n', strjoin(unique({extra.featureset}), ', '));
            for e = 1:numel(extra), extra(e).expected = []; extra(e).tol = []; end
            rows = [rows(:); reshape(orderfields(extra, rows), [], 1)];
        end
    else
        rows = default_rows(patientDir, o.FeatureSets, o.Side);
        fprintf('No stored expectations for %s: invariants only; a candidate file will be written.\n', fp);
    end
    runLabel = sprintf('CapsulePredictor_selftest_%s', char(datetime('now', 'Format', 'yyyyMMddHHmmss')));
    rows = rows(:)';                      % jsondecode returns a column struct array; keep one orientation
    outRows = rows;
    for r = 1:numel(rows)
        row = rows(r);
        t = tic;
        name = sprintf('e2e:%s:%s:%.2fmA', row.featureset, row.hemisphere, row.amplitude);
        try
            % --- interface contract of the feature engines and the GUI pipeline -----------------
            ctx = prepare_patient_context(patientDir, row.hemisphere);
            ctx.options.prefs.ext_oss_env = envPath;
            stimRow = row_to_stimrow(row, ctx);
            stimLabel = sprintf('%s_r%02d', runLabel, r);
            fsr = stimtable_featuresets(row.featureset);            % registry dispatch (engine, signature)
            ctx.conductor = fsr.conductor; if strcmp(ctx.conductor, 'none'), ctx.conductor = 'spm'; end
            if fsr.takesStimLabel
                feat = fsr.engine(stimRow, stimLabel, patientDir, ctx);
            else
                feat = fsr.engine(stimRow, patientDir, ctx);
            end
            model = load(fullfile(root, 'reference_data', 'models', [row.featureset, '.mat']));
            [prob, lo, up] = predict_capsule(feat, row.amplitude, model);
            outRows(r).result = struct('prob', prob, 'ci_low', lo, 'ci_up', up, 'feat', feat(:)');
            % invariants
            assert(all(isfinite(feat)) && numel(feat) == 10, 'feature vector not finite 1x10');
            assert(prob >= 0 && prob <= 1 && lo <= prob && prob <= up, 'probability / CI out of order');
            if isfield(row, 'expected') && ~isempty(row.expected)
                dp = abs(prob - row.expected.prob);
                df = max(abs(feat(:) - row.expected.feat(:)));
                if dp <= row.tol.prob && df <= row.tol.feat_abs
                    C(end+1, :) = {name, 'pass', sprintf('p=%.3f (|dp|=%.3f), max|dfeat|=%.2f', prob, dp, df), toc(t)}; %#ok<AGROW>
                else
                    C(end+1, :) = {name, 'fail', sprintf('p=%.3f vs %.3f (tol %.3f); max|dfeat|=%.2f (tol %.2f)', prob, row.expected.prob, row.tol.prob, df, row.tol.feat_abs), toc(t)}; %#ok<AGROW>
                end
            else
                C(end+1, :) = {name, 'pass', sprintf('p=%.3f [%.3f, %.3f], invariants only', prob, lo, up), toc(t)}; %#ok<AGROW>
            end
        catch ME
            C(end+1, :) = {name, 'fail', ME.message, toc(t)}; %#ok<AGROW>
        end
    end
    % 7 fastfield basis: superposition of StimFit's per-contact templates against a direct
    % OSS-DBS solve of the same fractionated configuration in the same representation
    % (lattice -> StimFit grid -> fibre nodes). Only when the patient has a StimFit library
    % and a fastfield model was requested; acceptance from the 2026-10-29 validation.
    ffSets = o.FeatureSets(cellfun(@(k) strcmp(stimtable_featuresets(k).representation, 'fastfield'), o.FeatureSets));
    if ~isempty(ffSets)
        t = tic; name = 'superposition';
        try
            hemi = rows(1).hemisphere;
            ctx = prepare_patient_context(patientDir, hemi); ctx.options.prefs.ext_oss_env = envPath; ctx.conductor = 'spm';
            Lib = stimfit_library_paths(patientDir, hemi, 'spm', ctx.numContacts);
            if ~Lib.complete
                C(end+1, :) = {name, 'skip', sprintf('no StimFit library for the %s side (%d files missing)', hemi, numel(Lib.missing)), toc(t)}; %#ok<AGROW>
            else
                frac = zeros(1, ctx.numContacts); frac(min(2, ctx.numContacts)) = -33; frac(min(3, ctx.numContacts)) = -33; frac(min(4, ctx.numContacts)) = -34;
                vars = [{'Hemisphere', 'Amplitude_mA', 'PulseWidth_us', 'IPG'}, arrayfun(@(k) sprintf('c%d', k), 1:ctx.numContacts, 'UniformOutput', false)];
                fracRow = cell2table([{categorical(string(hemi), {'left', 'right'}), 1.0, 60, 100}, num2cell(frac)], 'VariableNames', vars);
                fmB = fastfield_reference_fiber_max(fracRow, patientDir, ctx);                        % basis superposition
                ctx.verbose = false; [~, dinfo] = efield_reference_fiber_max(fracRow, patientDir, ctx); % direct solve (cached per configuration)
                csv = fullfile(patientDir, 'stimulations', 'native', dinfo.label, ['OSS_sim_files_' ctx.sideTag], 'Results', 'E_field_Lattice.csv');
                if ~isfile(csv)
                    C(end+1, :) = {name, 'skip', 'direct solve served from cache without its run folder; delete the cache entry to re-solve', toc(t)}; %#ok<AGROW>
                else
                    tpl = lattice_csv_to_template(csv, Lib.gridFile, 1.0);
                    g = load(Lib.gridFile); Gn = reshape(double(g.grid_native(:, :, :, 1:3)), [], 3); valid = all(isfinite(tpl), 2);
                    fmD = zeros(10, 100);
                    Fd = arrayfun(@(d) scatteredInterpolant(Gn(valid, :), tpl(valid, d), 'linear', 'none'), 1:3, 'UniformOutput', false);
                    for s = 1:10
                        fibs = double(ctx.segs_native{s}); V = [Fd{1}(fibs(:, 1:3)), Fd{2}(fibs(:, 1:3)), Fd{3}(fibs(:, 1:3))];
                        mag = sqrt(sum(V .^ 2, 2)); id = fibs(:, 4);
                        for f = 1:100, v = mag(id == f); v = v(isfinite(v)); if ~isempty(v), fmD(s, f) = max(v); end; end
                    end
                    m = fmD > 20; ratio = median(fmB(m) ./ fmD(m));
                    mdl = load(fullfile(root, 'reference_data', 'models', 'logfield_postop.mat'));
                    dpMax = 0;
                    for A = [1 3 5]
                        pB = predict_capsule(aggregate_logfield(fmB, A, 1), A, mdl); pD = predict_capsule(aggregate_logfield(fmD, A, 1), A, mdl);
                        dpMax = max(dpMax, abs(pB - pD));
                    end
                    detail = sprintf('peak ratio basis/direct %.3f (n=%d), max |dp| %.3f at 1/3/5 mA', ratio, nnz(m), dpMax);
                    if abs(ratio - 1) <= 0.03 && dpMax <= 0.02
                        C(end+1, :) = {name, 'pass', detail, toc(t)}; %#ok<AGROW>
                    else
                        C(end+1, :) = {name, 'fail', [detail, ' (tol: ratio within 0.97-1.03, |dp| <= 0.02)'], toc(t)}; %#ok<AGROW>
                    end
                end
            end
        catch ME
            C(end+1, :) = {name, 'fail', ME.message, toc(t)}; %#ok<AGROW>
        end
    end
    % 8 StimFit API: capsule_load / capsule_prob against the GUI path (run_capsule_pipeline) for one
    % fractionated setting whose weights are exact in both forms (2 mA, 25 % / 75 %), so the two
    % must agree bit for bit; plus the cost of one evaluation and of a whole monopolar review.
    if ~isempty(ffSets)
        t = tic; name = 'stimfit_api';
        key = ffSets{1}; if any(strcmp(ffSets, 'logfield_postop')), key = 'logfield_postop'; end
        try
            hemi = rows(1).hemisphere;
            M = capsule_load(key, patientDir, hemi);
            K = M.numContacts; cdist = zeros(K, 1); cdist(min(2, K)) = 0.5; cdist(min(3, K)) = 1.5;
            pApi = capsule_prob(M, cdist);
            frac = -100 * cdist' / 2;
            vars = [{'Hemisphere', 'Amplitude_mA', 'PulseWidth_us', 'IPG'}, arrayfun(@(k) sprintf('c%d', k), 1:K, 'UniformOutput', false)];
            guiRow = cell2table([{categorical(string(hemi), {'left', 'right'}), 2.0, 60, 100}, num2cell(frac)], 'VariableNames', vars);
            [~, pGui] = evalc('run_capsule_pipeline(guiRow, [runLabel ''_api''], patientDir, key, [], [], false)');
            nRep = 200; tt = tic; for i = 1:nRep, capsule_prob(M, cdist); end; msOne = 1000 * toc(tt) / nRep;
            review = kron(eye(K), 0.5:0.5:5);                                % every contact alone at 0.5..5 mA
            tt = tic; capsule_prob(M, review); msReview = 1000 * toc(tt);
            detail = sprintf('%s: API %.6f, GUI %.6f; %.1f ms per evaluation, %d-setting review %.0f ms; basis %d of %d fibre nodes', ...
                key, pApi, pGui, msOne, size(review, 2), msReview, M.basis.nNode, M.basis.nNodeAll);
            if isequal(pApi, pGui)
                C(end+1, :) = {name, 'pass', detail, toc(t)}; %#ok<AGROW>
            else
                C(end+1, :) = {name, 'fail', [detail, ' (API and GUI must agree exactly)'], toc(t)}; %#ok<AGROW>
            end
        catch ME
            if strcmp(ME.identifier, 'capsule_load:noLibrary')
                C(end+1, :) = {name, 'skip', ME.message, toc(t)}; %#ok<AGROW>
            else
                C(end+1, :) = {name, 'fail', ME.message, toc(t)}; %#ok<AGROW>
            end
        end
    end
    % monotonicity across amplitudes within a feature set (warn only)
    for fs = unique({rows.featureset})
        hasRes = arrayfun(@(x) isfield(x, 'result') && ~isempty(x.result), outRows);
        sel = find(strcmp({outRows.featureset}, fs{1}) & hasRes(:)');
        if numel(sel) >= 2
            [~, ord] = sort([outRows(sel).amplitude]);
            pr = arrayfun(@(x) x.result.prob, outRows(sel(ord)));
            if any(diff(pr) < -1e-9)
                C(end+1, :) = {['monotonic:', fs{1}], 'warn', sprintf('p not increasing with amplitude: %s', mat2str(pr, 3)), 0}; %#ok<AGROW>
            end
        end
    end
    if ~haveExpected
        cand.fingerprint = fp;
        cand.created = char(datetime('now', 'Format', 'yyyy-MM-dd''T''HH:mm:ss'));
        cand.leaddbs_commit = ''; cand.env_version = '';
        try
            pinfo = capsule_env_info('EnvPath', envPath);
            cand.leaddbs_commit = pinfo.LeadDBSCommit; cand.env_version = pinfo.EnvVersion;
        catch
        end
        cand.rows = outRows;
        for r = 1:numel(cand.rows)
            if isfield(cand.rows(r), 'result') && ~isempty(cand.rows(r).result)
                cand.rows(r).expected = cand.rows(r).result;
            end
            cand.rows(r).tol = default_tol(cand.rows(r).featureset);
        end
        if isfield(cand.rows, 'result')   % absent when every row failed: report the failures, don't crash here
            cand.rows = rmfield(cand.rows, 'result');
        end
        result.expected_candidate = fullfile(tempdir, [fp, '.json']);
        fid = fopen(result.expected_candidate, 'w'); fprintf(fid, '%s', jsonencode(cand, 'PrettyPrint', true)); fclose(fid);
        fprintf('Candidate expectation file written to %s (copy into tests/selftest_expected/ to freeze it).\n', result.expected_candidate);
    end
    if ~o.Keep
        d = dir(fullfile(patientDir, 'stimulations', 'native', [runLabel, '*']));
        for i = 1:numel(d)
            try
                rmdir(fullfile(d(i).folder, d(i).name), 's');
            catch ME
                fprintf('Could not remove run folder %s (%s); delete it by hand.\n', d(i).name, ME.message);
            end
        end
    end
end

%% report -----------------------------------------------------------------
T = cell2table(C, 'VariableNames', {'name', 'status', 'detail', 'seconds'});
fprintf('\n');
for i = 1:height(T)
    fprintf('  [%-4s] %-34s %s (%.1fs)\n', upper(T.status{i}), T.name{i}, T.detail{i}, T.seconds(i));
end
result.level  = level;
result.checks = T;
result.report = rep;
result.ok     = ~any(strcmp(T.status, 'fail'));
if result.ok
    fprintf('\nSELF-TEST PASSED (%d checks, %d skipped, %d warnings)\n\n', height(T), sum(strcmp(T.status, 'skip')), sum(strcmp(T.status, 'warn')));
else
    fprintf('\nSELF-TEST FAILED (%d of %d checks)\n\n', sum(strcmp(T.status, 'fail')), height(T));
    if o.Throw
        error('capsulePredictor_selftest:failed', 'See the table above.');
    end
end
end

%% ======================================================================
function fp = patient_fingerprint(patientDir)
% SHA-256 of the reconstruction file: the expectations are only valid for exactly this
% reconstruction. No subject identifier, so expectation files carry no subject code.
recoFiles = dir(fullfile(patientDir, 'reconstruction', '*_desc-reconstruction.mat'));
recoFiles = recoFiles(~startsWith({recoFiles.name}, '.'));
md = java.security.MessageDigest.getInstance('SHA-256');
fid = fopen(fullfile(recoFiles(1).folder, recoFiles(1).name), 'r'); b = fread(fid, inf, 'uint8=>uint8'); fclose(fid);
md.update(b);
h = lower(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2)', 1, []));
fp = ['reco_', h(1:12)];
end

function rows = default_rows(patientDir, featureSets, side)
% Two amplitudes on contact 2 of the first hemisphere with a reconstruction (or 'Side'); one row per feature
% set and amplitude. Fast feature sets first so a failure surfaces early. 1.0 mA is included because
% the E-field and VTA engines run their own OSS-DBS configuration (calcPAM=0, calcVAT=1) at 1.0 mA.
recoFiles = dir(fullfile(patientDir, 'reconstruction', '*_desc-reconstruction.mat'));
recon = load(fullfile(recoFiles(1).folder, recoFiles(1).name));
hemi = 'right';
if isempty(recon.reco.props(1).elmodel), hemi = 'left'; end
if nargin >= 3 && ~isempty(side)
    hemi = lower(side);
    idx = 1 + strcmp(hemi, 'left');
    assert(numel(recon.reco.props) >= idx && ~isempty(recon.reco.props(idx).elmodel), ...
        'capsulePredictor_selftest:noReco', 'No reconstruction for the %s hemisphere in %s', hemi, patientDir);
end
% registry order: fast sets first (distance, fastfield models), then the lattice solves, PAM last
reg = stimtable_featuresets();
cost = cellfun(@(r, o) 2 * strcmp(r, 'lattice') + 3 * (o), {reg.representation}, {reg.needsOSS}) + 10 * strcmp({reg.family}, 'pam');
[~, ord] = sort(cost); order = {reg(ord).key};          % sort is stable: ties keep registry order
featureSets = order(ismember(order, featureSets));
rows = struct('featureset', {}, 'hemisphere', {}, 'amplitude', {}, 'contact', {}, 'ipg', {}, 'pulsewidth', {});
for fs = featureSets
    for amp = [1.0 3.0]
        rows(end+1) = struct('featureset', fs{1}, 'hemisphere', hemi, 'amplitude', amp, 'contact', 2, 'ipg', 100, 'pulsewidth', 60); %#ok<AGROW>
    end
end
end

function tol = default_tol(featureset)
% Tolerances of a frozen end-to-end row: struct('prob', ..., 'feat_abs', ...).
%
% Lattice and PAM models (0.2.0 release validation, docs/VALIDATION.md): the
% simulation-based engines reproduce the paper's predictions and contact
% ranking, not the feature values to the point, because OSS-DBS meshing,
% lattice and axon seeding differ between builds. |dprob| <= 0.15 is the
% primary criterion; the feature tolerances bound the observed deviations.
%
% Fastfield models (StimFit integration, 2026-10-29): no solve of their own;
% features are read from the patient's StimFit library, which a fresh solve
% on the pinned environment reproduced exactly (ratio 1.0000). The only
% sources of change are the code path and a regenerated library, so the
% tolerances are tight: |dprob| <= 0.02 (the superposition acceptance).
fsr = stimtable_featuresets(featureset);
if strcmp(fsr.representation, 'fastfield')
    switch fsr.family
        case 'vta',      f = 2.0;   % percent of fibres
        case 'efield',   f = 5.0;   % V/m
        case 'logfield', f = 0.05;  % log(1 + V/m)
    end
    tol = struct('prob', 0.02, 'feat_abs', f);
    return
end
switch fsr.family
    case 'pam',      f = 20.0;    % percent activation points (observed max 14.6)
    case 'vta',      f = 35.0;    % percent of fibres (observed max 32 at 3 mA)
    case 'efield',   f = 250.0;   % V/m (observed max 221 at 3 mA, fibres at the contact)
    case 'logfield', f = 0.5;     % log(1 + V/m)
    case 'distance', f = 1e-6;    % mm, pure geometry (observed 0)
end
tol = struct('prob', 0.15, 'feat_abs', f);
end

function stimRow = row_to_stimrow(row, ctx)
% Builds the StimTable-shaped row the feature engines expect (interface contract), monopolar.
n = ctx.numContacts;
contacts = zeros(1, n);
contacts(row.contact) = -100;
vars = [{'Hemisphere', 'Amplitude_mA', 'PulseWidth_us', 'IPG'}, arrayfun(@(k) sprintf('c%d', k), 1:n, 'UniformOutput', false)];
vals = [{categorical(string(row.hemisphere), {'left', 'right'}), row.amplitude, row.pulsewidth, row.ipg}, num2cell(contacts)];
stimRow = cell2table(vals, 'VariableNames', vars);
end
