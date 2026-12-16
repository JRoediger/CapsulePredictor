function info = capsule_env_info(varargin)
% CAPSULE_ENV_INFO  Provenance stamp for one CapsulePredictor run (StimTable columns + JSON sidecar).
%
%   info = capsule_env_info()                                   current session, no model
%   info = capsule_env_info('EnvPath', p, 'ModelFile', f, 'FeatureSet', 'pam')
%   info = capsule_env_info(..., 'WriteTo', folder)             also writes <folder>/capsule_provenance.json
%   info = capsule_env_info(..., 'Verify', true)                error if the env stamp disagrees with the live env
%
% Fields that map 1:1 to the StimTable provenance columns (interface contract):
%   FeatureSet, ToolboxVersion, ModelHash, EnvVersion, LeadDBSCommit, Timestamp
% Additional fields for the JSON sidecar / bug reports:
%   ossdbs_commit, ossdbs_version, numerics, neuron, python, env_path, env_stamp_date,
%   leaddbs_version, leaddbs_root, leaddbs_dirty, leaddbs_remote, matlab, platform, host, model_file
%
% ModelHash is the first 12 hex digits of SHA-256 over the model file's bytes, so a user can verify it
% from a shell (certutil -hashfile / shasum -a 256). The compact model's metadata should carry the
% same hash of its export, which makes the two cross-checkable.
%
% EnvVersion is one string, e.g. '0.2.0|ossdbs@ecd217b7|ngsolve@6.2.2601|numpy@2.4.6|neuron@8.2.7',
% built from capsule_env_stamp.json written by ensure_capsule_ossdbs_env.

p = inputParser;
p.addParameter('EnvPath', '', @ischar);
p.addParameter('ModelFile', '', @ischar);
p.addParameter('FeatureSet', '', @ischar);
p.addParameter('WriteTo', '', @ischar);
p.addParameter('Verify', false, @islogical);
p.parse(varargin{:});
o = p.Results;

info = struct();
info.FeatureSet     = o.FeatureSet;
info.ToolboxVersion = capsule_version();
info.Timestamp      = char(datetime('now', 'TimeZone', 'local', 'Format', 'yyyy-MM-dd''T''HH:mm:ssXXX'));

%% Model --------------------------------------------------------------------
info.model_file = o.ModelFile;
info.ModelHash  = '';
if ~isempty(o.ModelFile)
    if ~isfile(o.ModelFile)
        error('capsule_env_info:model', 'Model file not found: %s', o.ModelFile);
    end
    h = file_sha256(o.ModelFile);
    info.ModelHash = h(1:12);
end

%% Environment --------------------------------------------------------------
envPath = o.EnvPath;
if isempty(envPath)
    try
        envPath = ensure_capsule_ossdbs_env('check');
    catch
        envPath = '';
    end
end
info.env_path       = envPath;
info.EnvVersion     = 'env-not-ready';
info.ossdbs_commit  = '';
info.ossdbs_version = '';
info.numerics       = struct();
info.neuron         = struct('version', '', 'method', '', 'location', '');
info.python         = '';
info.env_stamp_date = '';
stampFile = fullfile(envPath, 'capsule_env_stamp.json');
if ~isempty(envPath) && isfile(stampFile)
    s = jsondecode(fileread(stampFile));
    info.ossdbs_commit  = s.ossdbs_commit;
    info.ossdbs_version = s.ossdbs_version;
    info.numerics       = s.numerics;
    info.neuron         = s.neuron;
    info.python         = s.python;
    info.env_stamp_date = s.created_or_verified;
    info.EnvVersion = sprintf('%s|ossdbs@%s|ngsolve@%s|numpy@%s|neuron@%s', ...
        s.bootstrap_version, s.ossdbs_commit(1:8), s.numerics.ngsolve, s.numerics.numpy, s.neuron.version);
    if o.Verify
        ensure_capsule_ossdbs_env('check', 'Force', true);   % errors if the live env drifted from the pins
    end
end

%% Lead-DBS -----------------------------------------------------------------
info.leaddbs_root    = '';
info.leaddbs_version = 'unknown';
info.leaddbs_dirty   = 0;
info.leaddbs_remote  = '';
info.LeadDBSCommit   = 'unknown';
if exist('ea_getearoot', 'file') == 2
    root = strip(ea_getearoot, 'right', filesep);   % a trailing backslash would escape the closing quote below
    info.leaddbs_root = root;
    try
        info.leaddbs_version = strtrim(fileread(fullfile(root, '.version.txt')));
    catch
    end
    [s, out] = system(sprintf('git -C "%s" rev-parse HEAD', root));
    if s == 0 && numel(strtrim(out)) == 40
        commit = strtrim(out);
        % Windows: line endings only (CRLF checkout, LF index) are not local changes; a git without
        % Git for Windows' system config (e.g. NEURON's MSYS git first on PATH) would report every file.
        crlf = ''; if ispc, crlf = '-c core.autocrlf=true '; end
        [s, out] = system(sprintf('git %s-C "%s" status --porcelain --untracked-files=no', crlf, root));
        if s == 0
            lines = strsplit(strtrim(out), newline);
            info.leaddbs_dirty = numel(lines(~cellfun(@isempty, lines)));
        end
        [s, out] = system(sprintf('git -C "%s" remote get-url origin', root));
        if s == 0
            info.leaddbs_remote = strtrim(out);
        end
        info.LeadDBSCommit = commit(1:9);
        if info.leaddbs_dirty > 0
            info.LeadDBSCommit = [info.LeadDBSCommit, '+dirty'];
        end
    else
        info.LeadDBSCommit = ['v', info.leaddbs_version, '-nogit'];
    end
end

%% Machine ------------------------------------------------------------------
info.matlab   = version;
info.platform = computer;
try
    info.host = char(java.net.InetAddress.getLocalHost.getHostName);
catch
    info.host = '';
end

%% Sidecar ------------------------------------------------------------------
if ~isempty(o.WriteTo)
    if ~isfolder(o.WriteTo)
        mkdir(o.WriteTo);
    end
    fid = fopen(fullfile(o.WriteTo, 'capsule_provenance.json'), 'w');
    fprintf(fid, '%s', jsonencode(info, 'PrettyPrint', true));
    fclose(fid);
end
end

function h = file_sha256(f)
md = java.security.MessageDigest.getInstance('SHA-256');
fid = fopen(f, 'r'); bytes = fread(fid, inf, 'uint8=>uint8'); fclose(fid);
md.update(bytes);
h = lower(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2)', 1, []));
end
