function result = capsulePredictor_selftest(level, patientDir, varargin)
% CAPSULEPREDICTOR_SELFTEST  Installation self-test.
%
%   capsulePredictor_selftest                    == 'quick'
%   capsulePredictor_selftest('quick')           seconds, no patient data:
%       1. Lead-DBS compatibility (static), 2. pinned environment present and at the pins,
%       3. feature aggregation against stored golden vectors (synthetic OSS-DBS JSONs written to tempdir),
%       4. apply layer against the golden rows embedded in each model file (bit-level, 1e-10).
%   capsulePredictor_selftest('full')            ~10 min, no patient data (the default end-to-end test):
%       quick + a synthetic phantom subject generated from Lead-DBS's own MNI template
%       (capsule_phantom_subject, deformed so the native-space warp is exercised) +
%                5. dynamic ext_oss_env hook (ea_prepare_ossdbs returns our env),
%                6. end-to-end rows (capsule_selftest_plan: distance / E-field / VTA at 1-5 mA, PAM at
%                   4 mA) through the same functions the GUI uses, compared with
%                   tests/selftest_expected/phantom_v<N>.json:
%                   largest deviation of probability and CI bounds <= 0.01 perfect, <= 0.05 imperfect
%                   fit (warning), otherwise fail.
%       The result is recorded (capsule_selftest_state) and shown as the self-test badge in the GUI,
%       which runs this level in a background MATLAB (capsule_selftest_background).
%   capsulePredictor_selftest('full', patientDir)   ~30 min, a real Lead-DBS BIDS subject folder:
%       quick + 5 + 6 with every feature set at 1 and 3 mA, checking structural invariants only
%       (finite features, probability inside its CI, rising with amplitude); reference values come
%       from the phantom level. With a StimFit-facing model in 'FeatureSets' (*_postop, fastfield
%       representation) and a StimFit E-field library in the patient folder, two more checks run:
%                7. superposition: the fastfield basis against a direct solve of a fractionated
%                   configuration in the same representation;
%                8. stimfit_api: capsule_load / capsule_prob against the GUI path, bit for bit, and
%                   the cost of one evaluation and of a monopolar review.
%       Without a library both are skipped, and so are the *_postop end-to-end rows.
%   ... = capsulePredictor_selftest(..., 'FeatureSets', {'pam','distance'}, 'Keep', true, 'Throw', false, 'Side', 'left')
%   ... = capsulePredictor_selftest('full', '', 'StatusFile', f, 'StopFile', g, 'Record', false)
%         StatusFile: progress record for capsule_selftest_progress (rewritten after every step);
%         StopFile: the test stops before the next step once this file exists;
%         Record (default true): store the phantom result for the GUI badge.
%
% result: struct with .ok, .verdict ('passed' | 'imperfect' | 'failed' | 'cancelled' | 'unreferenced': phantom ran
%         cleanly but phantom_v<N>.json is missing, nothing to compare with), .summary, .level,
%         .checks (table name/status/detail/seconds), .report (compat report),
%         .expected_candidate (path, phantom level without stored expectations only)
%
% Guarantees: the quick level writes only to tempdir. The phantom level writes the phantom to
% <tempdir>/CapsulePredictor_selftest_phantom (deleted afterwards unless 'Keep'). The patient level
% writes OSS-DBS runs into <patient>/stimulations/native/CapsulePredictor_selftest_<timestamp>/ (deleted
% afterwards unless 'Keep') and never touches the patient's StimTable.mat or any Lead-DBS preference.

if nargin < 1 || isempty(level), level = 'quick'; end
if nargin < 2, patientDir = ''; end
% name-value options right after the level: capsulePredictor_selftest('quick', 'Throw', false)
if ischar(patientDir) && any(strcmpi(patientDir, {'FeatureSets', 'Keep', 'Throw', 'Side', 'StatusFile', 'StopFile', 'Record'}))
    varargin = [{patientDir}, varargin];
    patientDir = '';
end
level = lower(level);
assert(any(strcmp(level, {'quick', 'full'})), 'level must be ''quick'' or ''full''');
phantom = strcmp(level, 'full') && isempty(patientDir);
if strcmp(level, 'full') && ~phantom
    assert(isfolder(patientDir), 'Patient folder not found: %s', patientDir);
end
p = inputParser;
p.addParameter('FeatureSets', {'pam', 'vta', 'efield', 'distance'}, @iscellstr);
p.addParameter('Keep', false, @islogical);
p.addParameter('Throw', true, @islogical);
p.addParameter('Side', '', @(x) ischar(x) && any(strcmpi(x, {'', 'left', 'right'})));   % patient level: hemisphere of the e2e rows (default: first with a reconstruction)
p.addParameter('StatusFile', '', @ischar);
p.addParameter('StopFile', '', @ischar);
p.addParameter('Record', true, @islogical);
p.parse(varargin{:});
o = p.Results;

root = fileparts(mfilename('fullpath'));
expectedDir = fullfile(root, 'tests', 'selftest_expected');
C = {};   % name, status, detail, seconds
tAll = tic;
stopped = false;
plan = capsule_selftest_plan();

% Phantom level: rows and expectations are known up front, so the progress record lists every step.
if phantom
    fp = sprintf('phantom_v%d', plan.phantomVersion);
    expFile = fullfile(expectedDir, plan.expectedFile);
    haveExpected = isfile(expFile);
    if haveExpected
        E = jsondecode(fileread(expFile));
        rows = E.rows(:)';
    else
        rows = plan.rows;
    end
    rows = rows(ismember({rows.featureset}, o.FeatureSets));
end
S = status_init(o.StatusFile);
S = status_add(S, 'checks', plan.seconds.checks);
if phantom
    S = status_add(S, 'build phantom', plan.seconds.phantom);
    S = status_add_rows(S, rows, plan);
end
S = status_set(S, 'checks', 'running');

fprintf('\n=== CapsulePredictor %s self-test (%s%s) ===\n', capsule_version(), level, iif(phantom, ', phantom', ''));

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
S = status_set(S, 'checks', worst_status(C), sprintf('%d checks', size(C, 1)), toc(tAll));

%% full level ------------------------------------------------------------
if strcmp(level, 'full') && ~isempty(envPath)
    % phantom subject (generated from Lead-DBS's MNI template, see capsule_phantom_subject)
    phantomOk = true;
    if phantom
        [stopped, S] = stop_requested(o.StopFile, S);
        if ~stopped
            S = status_set(S, 'build phantom', 'running');
            t = tic;
            phantomRoot = fullfile(tempdir, 'CapsulePredictor_selftest_phantom');
            try
                patientDir = capsule_phantom_subject(phantomRoot);
                contacts = phantom_contacts(patientDir, plan.hemisphere);
                detail = sprintf('phantom v%d built', plan.phantomVersion);
                if haveExpected && isfield(E, 'phantom_contacts')
                    dgeo = max(abs(contacts - E.phantom_contacts), [], 'all');
                    if dgeo <= 1e-3
                        detail = sprintf('%s; contacts match the expectations (max |d| = %.1e mm)', detail, dgeo);
                    else
                        error('capsulePredictor_selftest:phantomChanged', ['The generated phantom differs from the one the ' ...
                            'expectations were made with (contacts off by %.3g mm): bump plan.phantomVersion and ' ...
                            'regenerate %s.'], dgeo, plan.expectedFile);
                    end
                end
                C(end+1, :) = {'phantom', 'pass', detail, toc(t)};
            catch ME
                phantomOk = false;
                C(end+1, :) = {'phantom', 'fail', ME.message, toc(t)};
            end
            S = status_set(S, 'build phantom', C{end, 2}, C{end, 3}, toc(t));
        end
    end

    if ~stopped && phantomOk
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
        if phantom
            if haveExpected
                fprintf('Stored expectations %s (%s): %d of %d rows selected.\n', plan.expectedFile, E.created, numel(rows), numel(E.rows));
            else
                fprintf('No stored expectations %s: invariants only; a candidate file will be written.\n', plan.expectedFile);
            end
        else
            % patient level: no reference values (the phantom provides those), invariants only
            haveExpected = false;
            rows = default_rows(patientDir, o.FeatureSets, o.Side);
            fprintf('Patient level: invariants only (reference values come from the phantom level).\n');
            S = status_add_rows(S, rows(:)', plan);
        end
        runLabel = sprintf('CapsulePredictor_selftest_%s', char(datetime('now', 'Format', 'yyyyMMddHHmmss')));
        rows = rows(:)';                      % jsondecode returns a column struct array; keep one orientation
        outRows = rows;
        for r = 1:numel(rows)
            row = rows(r);
            stepName = row_step_name(row);
            [stopped, S] = stop_requested(o.StopFile, S);
            if stopped, break, end
            S = status_set(S, stepName, 'running');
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
                if haveExpected
                    % graded on the larger of the probability and CI-bound deviations
                    [dev, dp, dci, df] = capsule_selftest_deviation(outRows(r).result, row.expected);
                    [st, lbl] = capsule_selftest_classify(dev, df, row.tol);
                    C(end+1, :) = {name, st, sprintf('%s: p=%.3f vs %.3f (|dp|=%.3f, CI |d|=%.3f), max|dfeat|=%.3g', ...
                        lbl, prob, row.expected.prob, dp, dci, df), toc(t)}; %#ok<AGROW>
                else
                    C(end+1, :) = {name, 'pass', sprintf('p=%.3f [%.3f, %.3f], invariants only', prob, lo, up), toc(t)}; %#ok<AGROW>
                end
            catch ME
                if strcmp(ME.identifier, 'fastfield_reference_fiber_max:noLibrary')
                    C(end+1, :) = {name, 'skip', ME.message, toc(t)}; %#ok<AGROW> *_postop row without a StimFit library
                else
                    C(end+1, :) = {name, 'fail', ME.message, toc(t)}; %#ok<AGROW>
                end
            end
            S = status_set(S, stepName, C{end, 2}, C{end, 3}, toc(t));
        end
        % 7 fastfield basis: superposition of StimFit's per-contact templates against a direct
        % OSS-DBS solve of the same fractionated configuration in the same representation
        % (lattice -> StimFit grid -> fibre nodes). Only when the patient has a StimFit library
        % and a fastfield model was requested; acceptance from the 2026-10-29 validation.
        ffSets = o.FeatureSets(cellfun(@(k) strcmp(stimtable_featuresets(k).representation, 'fastfield'), o.FeatureSets));
        if isempty(rows), hemiFF = plan.hemisphere; else, hemiFF = rows(1).hemisphere; end
        if ~isempty(ffSets) && ~stopped
            t = tic; name = 'superposition';
            try
                hemi = hemiFF;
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
        if ~isempty(ffSets) && ~stopped
            t = tic; name = 'stimfit_api';
            key = ffSets{1}; if any(strcmp(ffSets, 'efield_postop')), key = 'efield_postop'; end   % StimFit's default
            try
                hemi = hemiFF;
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
        if phantom && ~haveExpected && ~stopped
            cand.fingerprint = fp;
            cand.created = char(datetime('now', 'Format', 'yyyy-MM-dd''T''HH:mm:ss'));
            cand.leaddbs_commit = ''; cand.env_version = '';
            try
                pinfo = capsule_env_info('EnvPath', envPath);
                cand.leaddbs_commit = pinfo.LeadDBSCommit; cand.env_version = pinfo.EnvVersion;
            catch
            end
            cand.phantom_version  = plan.phantomVersion;
            cand.phantom_contacts = contacts;
            cand.rows = outRows;
            for r = 1:numel(cand.rows)
                if isfield(cand.rows(r), 'result') && ~isempty(cand.rows(r).result)
                    cand.rows(r).expected = cand.rows(r).result;
                end
                fsr = cand.rows(r).featureset;
                cand.rows(r).tol = struct('prob_pass', plan.tol.prob_pass, 'prob_fail', plan.tol.prob_fail, ...
                                          'feat_abs', plan.tol.feat_abs.(fsr));
            end
            if isfield(cand.rows, 'result')   % absent when every row failed: report the failures, don't crash here
                cand.rows = rmfield(cand.rows, 'result');
            end
            result.expected_candidate = fullfile(tempdir, [fp, '.json']);
            fid = fopen(result.expected_candidate, 'w'); fprintf(fid, '%s', jsonencode(cand, 'PrettyPrint', true)); fclose(fid);
            fprintf('Candidate expectation file written to %s (copy into tests/selftest_expected/ to freeze it).\n', result.expected_candidate);
        end
        if ~o.Keep && ~phantom
            d = dir(fullfile(patientDir, 'stimulations', 'native', [runLabel, '*']));
            for i = 1:numel(d)
                try
                    rmdir(fullfile(d(i).folder, d(i).name), 's');
                catch ME
                    fprintf('Could not remove run folder %s (%s); delete it by hand.\n', d(i).name, ME.message);
                end
            end
        end
    end   % ~stopped && phantomOk
    if phantom && ~o.Keep && exist('phantomRoot', 'var') && isfolder(phantomRoot)
        try
            rmdir(phantomRoot, 's');
        catch ME
            fprintf('Could not remove the phantom folder %s (%s).\n', phantomRoot, ME.message);
        end
    end
end

%% report -----------------------------------------------------------------
T = cell2table(C, 'VariableNames', {'name', 'status', 'detail', 'seconds'});
fprintf('\n');
for i = 1:height(T)
    fprintf('  [%-4s] %-34s %s (%.1fs)\n', upper(T.status{i}), T.name{i}, T.detail{i}, T.seconds(i));
end
nFail = sum(strcmp(T.status, 'fail'));
nWarn = sum(strcmp(T.status, 'warn'));
isE2E = startsWith(T.name, 'e2e:');
if stopped
    verdict = 'cancelled';
elseif nFail > 0
    verdict = 'failed';
elseif nWarn > 0
    verdict = 'imperfect';
elseif phantom && ~haveExpected
    verdict = 'unreferenced';   % ran cleanly, but there was nothing to compare with
else
    verdict = 'passed';
end
kind = iif(phantom, sprintf('Phantom (v%d)', plan.phantomVersion), iif(strcmp(level, 'full'), 'Patient', 'Quick'));
if strcmp(level, 'quick')
    summary = sprintf('%s self-test %s: %d checks in %.1f min.', kind, upper(verdict), height(T), toc(tAll) / 60);
elseif exist('haveExpected', 'var') && haveExpected
    summary = sprintf('%s self-test %s: %d checks, %d end-to-end rows (%d perfect, %d imperfect fit, %d failed) in %.1f min.', ...
        kind, upper(verdict), height(T), sum(isE2E), sum(isE2E & strcmp(T.status, 'pass')), ...
        sum(isE2E & strcmp(T.status, 'warn')), sum(isE2E & strcmp(T.status, 'fail')), toc(tAll) / 60);
else
    summary = sprintf('%s self-test %s: %d checks, %d end-to-end rows checked for invariants only (no stored reference values), %d failed, in %.1f min.', ...
        kind, upper(verdict), height(T), sum(isE2E), sum(isE2E & strcmp(T.status, 'fail')), toc(tAll) / 60);
end
result.level   = level;
result.checks  = T;
result.report  = rep;
result.ok      = nFail == 0 && ~stopped;
result.verdict = verdict;
result.summary = summary;
S.state   = iif(stopped, 'cancelled', 'done');
S.verdict = verdict;
S.summary = summary;
status_write(S);
if phantom && o.Record && ~stopped
    try
        capsule_selftest_state('record', result);
    catch ME
        fprintf('Could not record the self-test result (%s).\n', ME.message);
    end
end
fprintf('\n%s\n\n', summary);
if ~result.ok && ~stopped
    fprintf('SELF-TEST FAILED (%d of %d checks)\n\n', nFail, height(T));
    if o.Throw
        error('capsulePredictor_selftest:failed', 'See the table above.');
    end
end
end

%% ======================================================================
%% progress record (StatusFile) -------------------------------------------
function S = status_init(file)
% Keeps the launcher's 'start MATLAB' step (capsule_selftest_background) and closes it.
S = struct('file', file, 'state', 'running', 'launched', posixtime(datetime('now')), 'updated', [], ...
           'pid', feature('getpid'), 'steps', struct('name', {}, 'expected_s', {}, 'status', {}, ...
           'started', {}, 'seconds', {}, 'detail', {}));
if isempty(file), return, end
old = capsule_selftest_json('read', file);
if ~isempty(old) && isfield(old, 'launched')
    S.launched = old.launched;
    if isfield(old, 'steps') && ~isempty(old.steps) && strcmp(old.steps(1).name, 'start MATLAB')
        st = old.steps(1);
        S.steps(1) = struct('name', st.name, 'expected_s', st.expected_s, 'status', 'pass', ...
            'started', st.started, 'seconds', posixtime(datetime('now')) - st.started, 'detail', '');
    end
end
status_write(S);
end

function S = status_add(S, name, expected)
S.steps(end+1) = struct('name', name, 'expected_s', expected, 'status', 'pending', 'started', [], 'seconds', [], 'detail', '');
end

function S = status_add_rows(S, rows, plan)
seen = {};
for r = 1:numel(rows)
    fs = rows(r).featureset;
    if isfield(plan.seconds.row, fs), sRow = plan.seconds.row.(fs); sFirst = plan.seconds.firstRow.(fs);
    else, sRow = 2; sFirst = 60; end   % *_postop: fibre basis ~1 min per hemisphere, then seconds per row
    if any(strcmp(seen, fs)), sec = sRow; else, sec = sFirst; seen{end+1} = fs; end %#ok<AGROW>
    S = status_add(S, row_step_name(rows(r)), sec);
end
status_write(S);
end

function S = status_set(S, name, status, detail, seconds)
i = find(strcmp({S.steps.name}, name), 1);
if isempty(i), return, end
S.steps(i).status = status;
if strcmp(status, 'running')
    S.steps(i).started = posixtime(datetime('now'));
end
if nargin >= 4, S.steps(i).detail = detail; end
if nargin >= 5, S.steps(i).seconds = seconds; end
status_write(S);
end

function status_write(S)
if isempty(S.file), return, end
S.updated = posixtime(datetime('now'));
try
    capsule_selftest_json('write', S.file, rmfield(S, 'file'));
catch ME
    fprintf('Could not write the progress record (%s).\n', ME.message);
end
end

function [stopped, S] = stop_requested(stopFile, S)
stopped = ~isempty(stopFile) && isfile(stopFile);
if stopped
    for i = 1:numel(S.steps)
        if any(strcmp(S.steps(i).status, {'pending', 'running'})), S.steps(i).status = 'cancelled'; end
    end
    fprintf('\nStop requested: the self-test ends here.\n');
end
end

function n = row_step_name(row)
n = sprintf('%s %.2f mA', row.featureset, row.amplitude);
end

function s = worst_status(C)
s = 'pass';
if any(strcmp(C(:, 2), 'warn')), s = 'warn'; end
if any(strcmp(C(:, 2), 'fail')), s = 'fail'; end
end

function c = phantom_contacts(subjDir, hemi)
recoFiles = dir(fullfile(subjDir, 'reconstruction', '*_desc-reconstruction.mat'));
r = load(fullfile(recoFiles(1).folder, recoFiles(1).name));
c = r.reco.scrf.coords_mm{1 + strcmp(hemi, 'left')};
end

function out = iif(cond, a, b)
if cond, out = a; else, out = b; end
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
reg = stimtable_featuresets();                     % fastfield (*_postop) models are fast too: after distance
order = [{'distance'}, {reg(strcmp({reg.representation}, 'fastfield')).key}, {'efield', 'vta', 'pam'}];
featureSets = order(ismember(order, featureSets));
rows = struct('featureset', {}, 'hemisphere', {}, 'amplitude', {}, 'contact', {}, 'ipg', {}, 'pulsewidth', {});
for fs = featureSets
    for amp = [1.0 3.0]
        rows(end+1) = struct('featureset', fs{1}, 'hemisphere', hemi, 'amplitude', amp, 'contact', 2, 'ipg', 100, 'pulsewidth', 60); %#ok<AGROW>
    end
end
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
