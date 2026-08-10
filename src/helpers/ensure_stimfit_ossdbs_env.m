function envPath = ensure_stimfit_ossdbs_env()
% ENSURE_STIMFIT_OSSDBS_ENV  Create (if needed) and return the path to a
% dedicated OSS-DBS conda environment pinned to the SFB-ELAINE/OSS-DBSv2
% "StimFit" branch.
%
% Why this exists: Lead-DBS's shared 'OSS-DBSv2' conda environment
% (classes/conda_utils/environments/OSS-DBSv2.yml) installs OSS-DBS via a
% bare `pip install git+https://github.com/SFB-ELAINE/OSS-DBSv2.git` with
% no branch/commit pin. Whenever Lead-DBS bumps that yml's env_version
% (entirely upstream Lead-DBS's decision, unrelated to CapsulePredictor),
% ea_checkOSSDBSInstallv2 force-recreates the environment from whatever is
% on OSS-DBS's default branch at that moment -- a real reproducibility
% risk for anything relying on OSS-DBS's PAM behavior staying stable.
%
% This function instead creates a completely separate, distinctly-named
% environment (via `mamba env create --prefix`, not through Lead-DBS's
% named-environment registry), pinned to the StimFit branch. It is never
% touched by ea_checkOSSDBSInstallv2 or any Lead-DBS version-bump logic.
%
% Usage: pass the returned path as options.prefs.ext_oss_env before
% calling ea_genvat_butenko. ea_prepare_ossdbs.m checks this field first
% and, if set, uses ea_ext_env(options.prefs.ext_oss_env) directly --
% bypassing ea_conda_env/ea_checkOSSDBSInstallv2 (and their shared-env
% version checks) entirely.
%
% Output
%   envPath - absolute path to the environment's root folder.

envName = 'ossdbsv2-stimfit';
envPath = fullfile(ea_conda.install_path, 'envs', envName);

if isunix
    pythonExe = fullfile(envPath, 'bin', 'python');
else
    pythonExe = fullfile(envPath, 'python.exe');
end

if isfile(pythonExe)
    return;  % already created
end

if ~ea_conda.is_installed
    ea_conda.install;
end

ymlFile = fullfile(fileparts(mfilename('fullpath')), 'OSS-DBSv2-StimFit.yml');
mamba   = ea_conda.mamba_path;

fprintf('Creating dedicated OSS-DBS environment (StimFit branch) at %s ...\n', envPath);
[status, cmdout] = system([mamba, ' env create --yes --prefix ', ea_path_helper(envPath), ' --file ', ea_path_helper(ymlFile)]);
if status && contains(cmdout, 'unrecognized arguments')
    [status, cmdout] = system([mamba, ' env create --prefix ', ea_path_helper(envPath), ' --file ', ea_path_helper(ymlFile)]);
end

if status
    ea_delete(envPath);
    error('ensure_stimfit_ossdbs_env:create_failed', ...
        'Failed to create dedicated OSS-DBS environment:\n%s', cmdout);
end

system([mamba, ' clean -tpyq']);
fprintf('Dedicated OSS-DBS environment (StimFit branch) ready at %s\n', envPath);
end
