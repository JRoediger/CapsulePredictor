function report = check_leaddbs_compat(varargin)
% CHECK_LEADDBS_COMPAT  Verify that the Lead-DBS on the path exposes what CapsulePredictor calls.
%
%   report = check_leaddbs_compat()                           static checks only (seconds, no data)
%   report = check_leaddbs_compat('ElModel', name)            + electrode model support for `name`
%   report = check_leaddbs_compat('PatientDir', dir)          + electrode model read from the reconstruction
%   report = check_leaddbs_compat('PatientDir', dir, 'EnvPath', p)
%                                                             + DYNAMIC hook test: ea_prepare_ossdbs(options,S)
%                                                               must return an ea_ext_env pointing at p
%   report = check_leaddbs_compat(..., 'Throw', true)         error instead of returning on failure
%   report = check_leaddbs_compat(..., 'Quiet', true)         no printed table
%
% report: .ok (no fail), .nwarn, .leaddbs_root, .leaddbs_version, .leaddbs_commit, .leaddbs_dirty,
%         .leaddbs_remote, .known_good (logical), .checks (table: name, status, detail)
%
% What is covered and why (see FINALIZATION_PLAN "What CapsulePredictor actually needs from Lead-DBS"):
%   - direct entry points CapsulePredictor calls itself;
%   - the indirect functions ea_genvat_butenko relies on for our configuration (reco loading, electrode
%     specs, SPM segmentation, connectome warp, parameter writer, env plumbing, result converters);
%   - the ext_oss_env hook in ea_prepare_ossdbs (static: source inspection; dynamic: actual call);
%   - electrode model in ea_ossdbs_elmodel and ea_resolve_elspec giving 4 or 8 contacts;
%   - the Lead-DBS commit, compared against the commits the release was validated on (warn only).

p = inputParser;
p.addParameter('ElModel', '', @ischar);
p.addParameter('PatientDir', '', @ischar);
p.addParameter('EnvPath', '', @ischar);
p.addParameter('Throw', false, @islogical);
p.addParameter('Quiet', false, @islogical);
p.parse(varargin{:});
o = p.Results;

% Commits the release was validated against. The integration chat appends the upstream
% netstim/leaddbs develop commit of the release smoke test.
KNOWN_GOOD = { ...
    '89ff5606c8c9225485fdedf9d7744ebc64539ee4', 'Kinway25/leaddbs fork, 30 Apr 2026 (v2.6-3567), validation workstation'; ...
    '40a05976e25d8d91f783e6030fd491600689d7a4', 'netstim/leaddbs develop, 26 Oct 2026 (UPD: OSSv0.5.9), 0.2.0 smoke test: efield and pam rows identical to 89ff5606c'; ...
    };

% Note: `ea_fibformat` from the plan's list is a FIELD of the connectome .mat files, not a function.
% ea_space / ea_get_affine / ea_map_coords: the PLIC warp calls them directly with the patient's
% forwardTransform stub (distance, E-field and VTA feature engines).
DIRECT = {'ea_prefs', 'ea_getptopts', 'ea_genvat_butenko', 'ea_resolve_elspec', ...
          'ea_get_first_notempty_elmodel', 'ea_initializeS', 'ea_updatePAM_parameter', ...
          'ea_prepare_ossdbs', 'ea_getearoot', 'ea_getconnectomebase', 'ea_space', 'ea_get_affine', 'ea_map_coords'};
INDIRECT = {'ea_ext_env', 'ea_conda', 'ea_conda_env', 'ea_ossdbs_elmodel', 'ea_save_ossdbs_settings', ...
            'ea_load_reconstruction', 'ea_get_oss_reco', 'ea_segment_MRI', 'ea_prepare_fibers', ...
            'ea_get_oss_outputPaths', 'ea_ants_apply_transforms', ...
            'ea_convert_ossdbs_VTAs', 'ea_get_MNI_field_from_csv', 'ea_prefsdir', 'ea_path_helper', ...
            'ea_delete', 'ea_mkdir', 'ea_checkOSSDBSInstallv2'};

C = cell(0, 3);   % rows: name, status, detail (filled by the nested function add)

%% Lead-DBS root, version, commit -----------------------------------------
root = '';
if exist('ea_getearoot', 'file') == 2
    root = strip(ea_getearoot, 'right', filesep);   % no trailing separator: it would escape the closing quote in system() calls
end
if isempty(root) || ~isfolder(root)
    add('leaddbs_root', 'fail', 'ea_getearoot not on the MATLAB path; add Lead-DBS first');
    report = finish(C, root, '', '', 0, '', false, o);
    return
end
add('leaddbs_root', 'pass', root);

ver = 'unknown';
try
    ver = strtrim(fileread(fullfile(root, '.version.txt')));
catch
end
add('leaddbs_version', 'pass', ver);

[commit, dirty, remote] = git_state(root);
knownGood = false;
if isempty(commit)
    add('leaddbs_commit', 'warn', sprintf('%s (no git metadata: zip download?) - provenance will record the version only', ver));
else
    idx = find(strcmpi(KNOWN_GOOD(:, 1), commit), 1);
    knownGood = ~isempty(idx);
    if knownGood
        add('leaddbs_commit', 'pass', sprintf('%s = %s', commit(1:9), KNOWN_GOOD{idx, 2}));
    else
        add('leaddbs_commit', 'warn', sprintf('%s not among the validated commits (%s); run capsulePredictor_selftest(''full'') once', ...
            commit(1:9), strjoin(cellfun(@(c) c(1:9), KNOWN_GOOD(:, 1), 'UniformOutput', false), ', ')));
    end
    if dirty > 0
        add('leaddbs_clean', 'warn', sprintf('%d locally modified file(s) in the Lead-DBS checkout', dirty));
    else
        add('leaddbs_clean', 'pass', 'no local modifications');
    end
end

%% MATLAB side -----------------------------------------------------------
if isMATLABReleaseOlderThan('R2024a')
    add('matlab_version', 'fail', [version, ' (R2024a or newer required)']);
else
    add('matlab_version', 'pass', version);
end
if license('test', 'Statistics_Toolbox') && exist('norminv', 'file')
    add('statistics_toolbox', 'pass', 'available');
else
    add('statistics_toolbox', 'fail', 'Statistics and Machine Learning Toolbox missing (predict_capsule uses norminv)');
end
if exist('spm_vol', 'file') == 2   % a function, not exist('spm','file'): that is also true for any folder named spm (Lead-DBS has one)
    add('spm', 'pass', fileparts(which('spm_vol')));
else
    add('spm', 'fail', 'SPM12 not on the path (spm_vol not found; Lead-DBS needs SPM12 for the tissue segmentation)');
end
[gitStatus, ~] = system('git --version');
if gitStatus
    add('git', 'warn', 'git not on the PATH seen by MATLAB; needed once, to build the OSS-DBS environment');
else
    add('git', 'pass', 'available');
end

%% Entry points ------------------------------------------------------------
missing = DIRECT(~cellfun(@(f) any(exist(f) == [2 8]), DIRECT)); %#ok<EXIST>
if isempty(missing)
    add('direct_entry_points', 'pass', sprintf('%d functions found', numel(DIRECT)));
else
    add('direct_entry_points', 'fail', ['missing: ', strjoin(missing, ', ')]);
end
missing = INDIRECT(~cellfun(@(f) any(exist(f) == [2 8]), INDIRECT)); %#ok<EXIST>
if isempty(missing)
    add('indirect_functions', 'pass', sprintf('%d functions found', numel(INDIRECT)));
else
    add('indirect_functions', 'fail', ['missing: ', strjoin(missing, ', ')]);
end

%% ext_oss_env hook, static ---------------------------------------------
try
    src = fileread(which('ea_prepare_ossdbs'));
    hasField = ~isempty(regexp(src, 'options\.prefs\s*,\s*''ext_oss_env''', 'once')) || contains(src, 'prefs.ext_oss_env');
    hasCtor  = ~isempty(regexp(src, 'ea_ext_env\s*\(', 'once'));
    wslFirst = ~isempty(regexp(src, 'use_wsl', 'once')) && ~isempty(regexp(src, 'oss_bin_path', 'once'));
    if hasField && hasCtor
        detail = 'ea_prepare_ossdbs honours options.prefs.ext_oss_env via ea_ext_env';
        if wslFirst
            detail = [detail, '; use_wsl / oss_bin_path are tested first, so the pipeline must force them off in memory'];
        end
        add('ext_oss_env_hook_static', 'pass', detail);
    else
        add('ext_oss_env_hook_static', 'fail', 'ea_prepare_ossdbs no longer routes options.prefs.ext_oss_env to ea_ext_env');
    end
catch ME
    add('ext_oss_env_hook_static', 'fail', ME.message);
end

%% Electrode model ---------------------------------------------------------
elmodel = o.ElModel;
if isempty(elmodel) && ~isempty(o.PatientDir)
    try
        recoFiles = dir(fullfile(o.PatientDir, 'reconstruction', '*_desc-reconstruction.mat'));
        recoFiles = recoFiles(~startsWith({recoFiles.name}, '.'));
        recon = load(fullfile(recoFiles(1).folder, recoFiles(1).name));
        elmodel = ea_get_first_notempty_elmodel(recon.reco.props);
    catch ME
        add('reconstruction', 'fail', ['could not read the reconstruction: ', ME.message]);
    end
end
if ~isempty(elmodel)
    try
        supported = ismember(elmodel, ea_ossdbs_elmodel);
        tmp.elmodel = elmodel;
        tmp = ea_resolve_elspec(tmp);
        n = tmp.elspec.numContacts;
        if supported && any(n == [4 8])
            add('electrode_model', 'pass', sprintf('%s: OSS-DBS supported, %d contacts', elmodel, n));
        elseif ~supported
            add('electrode_model', 'fail', sprintf('%s is not in ea_ossdbs_elmodel', elmodel));
        else
            add('electrode_model', 'fail', sprintf('%s has %d contacts; CapsulePredictor supports 4 or 8', elmodel, n));
        end
    catch ME
        add('electrode_model', 'fail', ME.message);
    end
end

%% Connectome --------------------------------------------------------------
connBase = fullfile(root, 'connectomes', 'dMRI_MultiTract');
if exist('ea_getconnectomebase', 'file') == 2
    connBase = strip(ea_getconnectomebase('dmri_multitract'), 'right', filesep);   % prefs.lc.datadir if set: where OSS-DBS reads tracts
end
connDir = fullfile(connBase, 'PLIC_Sahin2026');
nSeg = numel(dir(fullfile(connDir, 'Seg_*.mat')));
if nSeg >= 20
    add('connectome', 'pass', connDir);
else
    add('connectome', 'warn', sprintf('%d/20 segment files at %s (installed on first launch by ensure_connectome_installed)', nSeg, connDir));
end

%% ext_oss_env hook, dynamic --------------------------------------------
if ~isempty(o.PatientDir) && ~isempty(o.EnvPath)
    try
        options = ea_prefs('');
        options = ea_getptopts(o.PatientDir, options);
        options.native = 1; options.stimSetMode = 0; options.orignative = 1; options.groupmode = 0;
        options.prefs.ext_oss_env  = o.EnvPath;
        options.prefs.use_wsl      = false;
        options.prefs.oss_bin_path = 'None';
        vs = options.prefs.machine.vatsettings;
        vs.butenko_calcPAM = 1; vs.butenko_calcVAT = 0; vs.butenko_segmAlg = 'SPM';
        options.prefs.machine.vatsettings = vs;
        S = ea_initializeS('capsule_compat_check', options);   %#ok<NASGU> used inside the evalc string
        % ea_prepare_ossdbs returns [settings, S, env] at 89ff5606c; capture every output and
        % pick the ea_ext_env instance so a changed output order upstream does not break the check.
        outs = cell(1, max(1, nargout('ea_prepare_ossdbs')));
        [~, outs{:}] = evalc('ea_prepare_ossdbs(options, S)');
        isEnv = cellfun(@(x) isa(x, 'ea_ext_env'), outs);
        env = outs(isEnv);                                    % empty cell when no output is an ea_ext_env
        if ~isempty(env), env = env{1}; end
        if ~isempty(env) && strcmp(strip(env.path, 'right', filesep), strip(o.EnvPath, 'right', filesep))
            add('ext_oss_env_hook_dynamic', 'pass', sprintf('ea_prepare_ossdbs returned ea_ext_env(%s)', o.EnvPath));
        else
            add('ext_oss_env_hook_dynamic', 'fail', 'ea_prepare_ossdbs did not return an ea_ext_env for the given path');
        end
    catch ME
        add('ext_oss_env_hook_dynamic', 'fail', ME.message);
    end
end

report = finish(C, root, ver, commit, dirty, remote, knownGood, o);

    function add(name, status, detail)
        C(end+1, :) = {name, status, detail};
    end
end

%% ======================================================================
function [commit, dirty, remote] = git_state(root)
commit = ''; dirty = 0; remote = '';
if ~isfolder(fullfile(root, '.git')) && ~isfile(fullfile(root, '.git'))
    return
end
[s, out] = system(sprintf('git -C "%s" rev-parse HEAD', root));
if s == 0 && numel(strtrim(out)) == 40
    commit = strtrim(out);
else
    return
end
crlf = ''; if ispc, crlf = '-c core.autocrlf=true '; end   % CRLF-only differences are not local changes
[s, out] = system(sprintf('git %s-C "%s" status --porcelain --untracked-files=no', crlf, root));
if s == 0
    lines = strsplit(strtrim(out), newline);
    dirty = numel(lines(~cellfun(@isempty, lines)));
end
[s, out] = system(sprintf('git -C "%s" remote get-url origin', root));
if s == 0
    remote = strtrim(out);
end
end

function report = finish(C, root, ver, commit, dirty, remote, knownGood, o)
T = cell2table(C, 'VariableNames', {'name', 'status', 'detail'});
report.ok              = ~any(strcmp(T.status, 'fail'));
report.nwarn           = sum(strcmp(T.status, 'warn'));
report.leaddbs_root    = root;
report.leaddbs_version = ver;
report.leaddbs_commit  = commit;
report.leaddbs_dirty   = dirty;
report.leaddbs_remote  = remote;
report.known_good      = knownGood;
report.checks          = T;
if ~o.Quiet
    fprintf('\nLead-DBS compatibility check (%s)\n', root);
    for i = 1:height(T)
        fprintf('  [%-4s] %-26s %s\n', upper(T.status{i}), T.name{i}, T.detail{i});
    end
    fprintf('\n');
end
if o.Throw && ~report.ok
    bad = T(strcmp(T.status, 'fail'), :);
    error('check_leaddbs_compat:failed', 'Lead-DBS compatibility check failed:\n%s', ...
        strjoin(strcat('  - ', bad.name, ': ', bad.detail), newline));
end
end
