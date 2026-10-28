function envPath = ensure_capsule_ossdbs_env(varargin)
% ENSURE_CAPSULE_OSSDBS_ENV  Create/verify the pinned OSS-DBS environment, return its path.
%
%   envPath = ensure_capsule_ossdbs_env()           create or repair as needed (idempotent, resumable)
%   envPath = ensure_capsule_ossdbs_env('check')    verify only, never modify; error listing what is missing
%   pins    = ensure_capsule_ossdbs_env('pins')     the pin table (commit, package versions, NEURON, env name)
%   envPath = ensure_capsule_ossdbs_env(..., 'Force', true)    re-verify even if verified earlier this session
%   envPath = ensure_capsule_ossdbs_env(..., 'EnvName', name)  testing only: build under another prefix
%
% The environment is SHARED with StimFit (same prefix name, same yml, same pins). Pass the
% returned path in memory as
%     options.prefs.ext_oss_env = envPath;
%     options.prefs.use_wsl     = false;      % ea_prepare_ossdbs tests these two BEFORE ext_oss_env
%     options.prefs.oss_bin_path = 'None';
% ea_prepare_ossdbs then wraps it in ea_ext_env and bypasses ea_conda_env/ea_checkOSSDBSInstallv2.
% That bypass is also why NEURON is handled HERE: ea_checkOSSDBSInstallv2 is the only place
% Lead-DBS installs NEURON, and it never runs on the ext_oss_env path.
%
% Stages (each verified independently, so an interrupted bootstrap resumes where it stopped):
%   1 conda     miniforge through Lead-DBS's ea_conda (Lead-DBS stores prefs.conda.install_path itself)
%   2 env       `mamba env create --prefix <envPath> --file <yml>`: python 3.11, pip 23.3.1, OSS-DBSv2 @ commit
%   3 ossdbs    dist-info/direct_url.json commit_id == pins.ossdbs_commit, else pip reinstall at the pin
%   4 numerics  ngsolve / netgen-mesher 6.2.2601, netgen-occt 7.8.1, numpy 2.4.6 via `pip install --no-deps`
%               (the ossdbs commit pins ngsolve==6.2.2307, whose vectorised point evaluation is broken
%               with numpy 2.x: spatially constant E-fields, 0 % activation; StimFit fix of 2026-08-11)
%   5 neuron    Windows: NEURON 8.2.7 NSIS installer into <ea_prefsdir>/neuron (Lead-DBS's own location,
%               so the two never double-install), a .pth file in the env so `import neuron` works without
%               the installer's global PYTHONPATH, and NEURONHOME/PATH set for THIS MATLAB session (the
%               installer writes them to the user registry, which a running MATLAB does not see).
%               Linux/macOS: `pip install neuron==8.2.7` (the ossdbs commit already requires it there).
%   6 stamp     <envPath>/capsule_env_stamp.json, read by capsule_env_info for provenance
%
% Writes nothing to ea_prefs_user.m / ea_prefs_user.mat. Needs `git` on PATH (pip clones the pin).

persistent verifiedPath

[mode, opts] = parse_args(varargin{:});
pins = pin_table();
if strcmp(mode, 'pins')
    envPath = pins;
    return
end
if ~isempty(opts.EnvName)
    pins.env_name = opts.EnvName;
end
checkOnly = strcmp(mode, 'check');

if ~checkOnly && ~opts.Force && ~isempty(verifiedPath) && isfolder(verifiedPath) && isempty(opts.EnvName)
    envPath = verifiedPath;
    return
end

problems = {};

%% Stage 1: conda ---------------------------------------------------------
if ~ea_conda.is_installed
    if checkOnly
        problems{end+1} = 'miniforge (conda) is not installed (ea_conda.is_installed = false).';
    else
        fprintf('[capsule env] Installing miniforge via Lead-DBS (ea_conda.install) ...\n');
        ea_conda.install;
    end
end
envPath   = fullfile(ea_conda.install_path, 'envs', pins.env_name);
pythonExe = python_exe(envPath);

%% Stage 2: environment ---------------------------------------------------
if ~isfile(pythonExe)
    if checkOnly
        problems{end+1} = sprintf('Environment missing or incomplete at %s.', envPath);
    else
        require_git();
        if isfolder(envPath)
            fprintf('[capsule env] Incomplete environment found at %s, removing it before re-creating.\n', envPath);
            ea_delete(envPath);
        end
        create_env(envPath, pins);
    end
end

%% Stage 3: OSS-DBS pin ---------------------------------------------------
if isfile(pythonExe)
    [ok, found] = ossdbs_pin_ok(envPath, pins);
    if ~ok
        if checkOnly
            problems{end+1} = sprintf('ossdbs is not at the pinned commit (found: %s, expected %s).', found, pins.ossdbs_commit);
        else
            require_git();
            fprintf('[capsule env] Installing OSS-DBSv2 @ %s ...\n', pins.ossdbs_commit(1:8));
            pip(envPath, sprintf('install --quiet "git+%s@%s"', pins.ossdbs_repo, pins.ossdbs_commit));
            [ok, found] = ossdbs_pin_ok(envPath, pins);
            if ~ok
                error('ensure_capsule_ossdbs_env:ossdbs_pin', 'ossdbs still not at the pin after install (found %s).', found);
            end
        end
    end
end

%% Stage 4: numerics override ---------------------------------------------
if isfile(pythonExe)
    missing = numerics_missing(envPath, pins);
    if ~isempty(missing)
        if checkOnly
            problems{end+1} = ['Numerics override not applied: ', strjoin(missing, ', ')];
        else
            fprintf('[capsule env] Applying numerics pin (%s) ...\n', strjoin(missing, ', '));
            spec = '';
            for i = 1:size(pins.numerics, 1)
                spec = [spec, sprintf(' "%s==%s"', pins.numerics{i, 1}, pins.numerics{i, 2})]; %#ok<AGROW>
            end
            pip(envPath, ['install --no-deps --quiet', spec]);
            missing = numerics_missing(envPath, pins);
            if ~isempty(missing)
                error('ensure_capsule_ossdbs_env:numerics', 'Numerics pin failed for: %s', strjoin(missing, ', '));
            end
        end
    end
end

%% Stage 5: NEURON --------------------------------------------------------
neuronInfo = struct('version', '', 'method', '', 'location', '');
if isfile(pythonExe)
    [ok, neuronInfo, why] = neuron_ok(envPath, pins, ~checkOnly);
    if ~ok
        if checkOnly
            problems{end+1} = ['NEURON not usable from the environment: ', why];
        else
            if ispc
                install_neuron_windows(envPath, pins);
            else
                fprintf('[capsule env] Installing NEURON %s via pip ...\n', pins.neuron);
                pip(envPath, sprintf('install --quiet "neuron==%s"', pins.neuron));
            end
            [ok, neuronInfo, why] = neuron_ok(envPath, pins, true);
            if ~ok
                error('ensure_capsule_ossdbs_env:neuron', 'NEURON still not usable after install: %s', why);
            end
        end
    end
end

%% Stage 6: stamp ---------------------------------------------------------
if isempty(problems) && isfile(pythonExe)
    stampFile = fullfile(envPath, 'capsule_env_stamp.json');
    if checkOnly
        if ~isfile(stampFile)
            problems{end+1} = sprintf('Stamp file missing (%s); run ensure_capsule_ossdbs_env() once.', stampFile);
        end
    else
        write_stamp(envPath, pins, neuronInfo);
    end
end

if ~isempty(problems)
    error('ensure_capsule_ossdbs_env:not_ready', ...
        ['The pinned OSS-DBS environment is not ready:\n  - %s\n' ...
         'Run ensure_capsule_ossdbs_env() (no argument) to create or repair it.'], ...
        strjoin(problems, sprintf('\n  - ')));
end

if isempty(opts.EnvName)
    verifiedPath = envPath;
end
end

%% ======================================================================
function pins = pin_table()
pins.env_name          = 'ossdbsv2-stimfit';
pins.yml               = fullfile(fileparts(mfilename('fullpath')), 'OSS-DBSv2-CapsulePredictor.yml');
pins.python            = '3.11';
pins.ossdbs_repo       = 'https://github.com/SFB-ELAINE/OSS-DBSv2.git';
pins.ossdbs_commit     = 'ecd217b7ad3b24c2a6d5ad5f9942b452b855e1e3';   % branch StimFit, 5 Aug 2026
pins.numerics          = {'ngsolve',       '6.2.2601'; ...
                          'netgen-mesher', '6.2.2601'; ...
                          'netgen-occt',   '7.8.1'; ...
                          'numpy',         '2.4.6'};
pins.neuron            = '8.2.7';
pins.neuron_win_url    = sprintf(['https://github.com/neuronsimulator/nrn/releases/download/%s/' ...
                                  'nrn-%s.w64-mingw-py-39-310-311-312-313-setup.exe'], pins.neuron, pins.neuron);
pins.bootstrap_version = '2.0.0';
end

function [mode, opts] = parse_args(varargin)
mode = 'ensure';
if ~isempty(varargin) && ischar(varargin{1}) && any(strcmpi(varargin{1}, {'check', 'pins', 'ensure'}))
    mode = lower(varargin{1});
    varargin(1) = [];
end
p = inputParser;
p.addParameter('Force', false, @islogical);
p.addParameter('EnvName', '', @ischar);
p.parse(varargin{:});
opts = p.Results;
end

function exe = python_exe(envPath)
if ispc
    exe = fullfile(envPath, 'python.exe');
else
    exe = fullfile(envPath, 'bin', 'python');
end
end

function sp = site_packages(envPath)
if ispc
    sp = fullfile(envPath, 'Lib', 'site-packages');
else
    d = dir(fullfile(envPath, 'lib', 'python3*'));
    d = d([d.isdir]);
    if isempty(d)
        sp = '';
        return
    end
    sp = fullfile(d(1).folder, d(1).name, 'site-packages');
end
end

function [status, out] = run_in_env(envPath, cmd)
% Same PATH convention as ea_ext_env.system, without depending on Lead-DBS being on the path.
pathEnv = getenv('PATH');
if ispc
    setenv('PATH', [envPath, ';', fullfile(envPath, 'Scripts'), ';', fullfile(envPath, 'Library', 'bin'), ';', pathEnv]);
else
    setenv('PATH', [fullfile(envPath, 'bin'), ':', pathEnv]);
end
cleanup = onCleanup(@() setenv('PATH', pathEnv)); %#ok<NASGU>
[status, out] = system(cmd);
out = strtrim(out);
end

function pip(envPath, args)
[status, out] = run_in_env(envPath, [quote(python_exe(envPath)), ' -m pip ', args]);
if status
    error('ensure_capsule_ossdbs_env:pip', 'pip %s failed:\n%s', args, out);
end
end

function q = quote(p)
if ispc
    q = ['"', p, '"'];
else
    q = regexprep(p, '[[](){}''"; &]', '\\$0');
end
end

function require_git()
[status, ~] = system('git --version');
if status
    error('ensure_capsule_ossdbs_env:no_git', ...
        ['git was not found on the PATH seen by MATLAB. pip needs it to fetch the pinned OSS-DBSv2 commit.\n' ...
         'Install git (https://git-scm.com), restart MATLAB and run ensure_capsule_ossdbs_env() again.']);
end
end

function create_env(envPath, pins)
mamba = ea_conda.mamba_path;
fprintf('[capsule env] Creating pinned OSS-DBS environment at %s (several GB, 5-15 min) ...\n', envPath);
cmd = [quote(mamba), ' env create --yes --prefix ', quote(envPath), ' --file ', quote(pins.yml)];
[status, cmdout] = system(cmd);
if status && contains(cmdout, 'unrecognized arguments')
    [status, cmdout] = system(strrep(cmd, ' --yes', ''));
end
if status
    ea_delete(envPath);   % leave nothing half-built; the next call starts stage 2 again
    error('ensure_capsule_ossdbs_env:create_failed', 'mamba env create failed:\n%s', cmdout);
end
system([quote(mamba), ' clean -tpyq']);
end

function [ok, found] = ossdbs_pin_ok(envPath, pins)
ok = false; found = 'not installed';
sp = site_packages(envPath);
hits = dir(fullfile(sp, 'ossdbs-*.dist-info'));
if isempty(hits)
    return
end
du = fullfile(hits(1).folder, hits(1).name, 'direct_url.json');
if ~isfile(du)
    found = [hits(1).name, ' (no direct_url.json: not a git install)'];
    return
end
try
    j = jsondecode(fileread(du));
    found = j.vcs_info.commit_id;
catch
    found = 'unreadable direct_url.json';
    return
end
ok = strcmpi(found, pins.ossdbs_commit);
end

function missing = numerics_missing(envPath, pins)
missing = {};
sp = site_packages(envPath);
for i = 1:size(pins.numerics, 1)
    pkg = pins.numerics{i, 1}; want = pins.numerics{i, 2};
    hits = dir(fullfile(sp, [strrep(pkg, '-', '_'), '-*.dist-info']));
    have = 'none';
    if ~isempty(hits)
        tok = regexp(hits(1).name, '-([^-]+)\.dist-info$', 'tokens', 'once');
        if ~isempty(tok), have = tok{1}; end
    end
    if ~strcmp(have, want)
        missing{end+1} = sprintf('%s==%s (have %s)', pkg, want, have);
    end
end
end

function [ok, info, why] = neuron_ok(envPath, pins, allowWrite)
% allowWrite=false (check mode): only in-memory session variables are set; the .pth file is reported
% as missing instead of written.
ok = false; why = '';
info = struct('version', '', 'method', '', 'location', '');
if ispc
    installFolder = fullfile(ea_prefsdir, 'neuron');
    info.method   = 'nsis-installer';
    info.location = installFolder;
    if ~isfile(fullfile(installFolder, 'bin', 'mknrndll.bat')) || ~isfolder(fullfile(installFolder, 'lib', 'python', 'neuron'))
        why = sprintf('NEURON installation not found at %s', installFolder);
        return
    end
    set_neuron_session_env(installFolder);
    if allowWrite
        ensure_neuron_pth(envPath, installFolder);
    elseif ~isfile(fullfile(site_packages(envPath), 'capsulepredictor_neuron.pth'))
        why = 'capsulepredictor_neuron.pth missing in the environment (import relies on the global PYTHONPATH)';
        return
    end
else
    info.method   = 'pip';
    info.location = envPath;
end
[status, out] = run_in_env(envPath, [quote(python_exe(envPath)), ' -c "import neuron; print(neuron.__version__)"']);
if status
    why = sprintf('`import neuron` failed in the environment:\n%s', out);
    return
end
lines = strsplit(out, newline);
info.version = strtrim(lines{end});
if ~startsWith(info.version, pins.neuron)
    why = sprintf('NEURON version %s found, %s required', info.version, pins.neuron);
    return
end
if ispc
    [status, ~] = run_in_env(envPath, 'where mknrndll');
else
    [status, ~] = run_in_env(envPath, 'which nrnivmodl');
end
if status
    why = 'NEURON mechanism compiler (mknrndll / nrnivmodl) not on PATH';
    return
end
ok = true;
end

function set_neuron_session_env(installFolder)
% In-memory only. The NSIS installer writes PATH / NEURONHOME / PYTHONPATH to HKCU\Environment,
% which a MATLAB started before the install never sees; Lead-DBS silently relies on a restart.
binDir = fullfile(installFolder, 'bin');
mingw  = fullfile(installFolder, 'mingw', 'usr', 'bin');
p = getenv('PATH');
parts = strsplit(p, ';');
if ~any(strcmpi(parts, binDir))
    setenv('PATH', [binDir, ';', mingw, ';', p]);
end
setenv('NEURONHOME', installFolder);   % neuron/__init__.py: os.add_dll_directory(NEURONHOME/bin)
end

function ensure_neuron_pth(envPath, installFolder)
% Scoped replacement for the installer's global PYTHONPATH: the env finds NEURON's python
% package on its own, and other conda envs stay untouched.
pth  = fullfile(site_packages(envPath), 'capsulepredictor_neuron.pth');
want = fullfile(installFolder, 'lib', 'python');
if isfile(pth) && strcmp(strtrim(fileread(pth)), want)
    return
end
fid = fopen(pth, 'w'); fprintf(fid, '%s\n', want); fclose(fid);
end

function install_neuron_windows(envPath, pins)
% Mirrors ea_checkOSSDBSInstallv2 (same install folder, same silent installer), two differences:
%  - /D= is passed unquoted: NSIS requires the last argument to be the raw path; quotes break it
%    when the user folder contains a space;
%  - NEURONHOME / PATH / .pth are set for this session afterwards (no MATLAB restart needed).
installFolder = fullfile(ea_prefsdir, 'neuron');
installer = fullfile(ea_prefsdir, 'temp', sprintf('nrn-%s.exe', pins.neuron));
ea_mkdir(fileparts(installer));
fprintf('[capsule env] Downloading NEURON %s for Windows ...\n', pins.neuron);
try
    websave(installer, pins.neuron_win_url);
catch ME
    error('ensure_capsule_ossdbs_env:neuron_download', 'NEURON download failed: %s', ME.message);
end
uninstaller = fullfile(installFolder, 'uninstall.exe');
if isfile(uninstaller)
    fprintf('[capsule env] Removing previous NEURON installation ...\n');
    system(['"', uninstaller, '" /S']);
elseif isfolder(installFolder)
    ea_delete(installFolder);
    [~, ~] = system('reg delete "HKCU\Software\NEURON_Simulator\nrn" /v Install_Dir /f');
end
fprintf('[capsule env] Installing NEURON %s to %s ...\n', pins.neuron, installFolder);
[status, out] = system(['start /b /wait "Install NEURON" "', installer, '" /S /D=', installFolder]);
ea_delete(installer);
if status || ~isfile(fullfile(installFolder, 'bin', 'mknrndll.bat'))
    error('ensure_capsule_ossdbs_env:neuron_install', 'NEURON installer failed:\n%s', out);
end
set_neuron_session_env(installFolder);
ensure_neuron_pth(envPath, installFolder);
end

function write_stamp(envPath, pins, neuronInfo)
[~, pyver] = run_in_env(envPath, [quote(python_exe(envPath)), ' -c "import sys; print(sys.version.split()[0])"']);
sp = site_packages(envPath);
oss = dir(fullfile(sp, 'ossdbs-*.dist-info'));
ossver = regexp(oss(1).name, '^ossdbs-(.*)\.dist-info$', 'tokens', 'once');
stamp = struct();
stamp.stamp_schema        = 1;
stamp.bootstrap_version   = pins.bootstrap_version;
stamp.env_name            = pins.env_name;
stamp.env_path            = envPath;
stamp.created_or_verified = char(datetime('now', 'TimeZone', 'local', 'Format', 'yyyy-MM-dd''T''HH:mm:ssXXX'));
stamp.platform            = computer;
stamp.python              = strtrim(pyver);
stamp.ossdbs_commit       = pins.ossdbs_commit;
stamp.ossdbs_version      = ossver{1};
stamp.numerics            = cell2struct(pins.numerics(:, 2), strrep(pins.numerics(:, 1), '-', '_'), 1);
stamp.neuron              = neuronInfo;
stamp.yml_sha256          = file_sha256(pins.yml);
stamp.shared_with         = {'CapsulePredictor', 'StimFit'};
fid = fopen(fullfile(envPath, 'capsule_env_stamp.json'), 'w');
fprintf(fid, '%s', jsonencode(stamp, 'PrettyPrint', true));
fclose(fid);
end

function h = file_sha256(f)
md = java.security.MessageDigest.getInstance('SHA-256');
fid = fopen(f, 'r'); bytes = fread(fid, inf, 'uint8=>uint8'); fclose(fid);
md.update(bytes);
h = lower(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2)', 1, []));
end
