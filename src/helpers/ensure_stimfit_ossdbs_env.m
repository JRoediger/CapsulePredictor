function envPath = ensure_stimfit_ossdbs_env()
% ENSURE_STIMFIT_OSSDBS_ENV  Create (if needed) and return the path to a
% dedicated OSS-DBS conda environment pinned to the SFB-ELAINE/OSS-DBSv2
% "StimFit" branch.
%
% Why this exists: Lead-DBS's shared 'OSS-DBSv2' conda environment
% (classes/conda_utils/environments/OSS-DBSv2.yml) installs OSS-DBS via a
% bare `pip install git+https://github.com/SFB-ELAINE/OSS-DBSv2.git` with
% no branch/commit pin. Whenever Lead-DBS bumps that yml's env_version
% (entirely upstream Lead-DBS's decision, unrelated to StimFit),
% ea_checkOSSDBSInstallv2 force-recreates the environment from whatever is
% on OSS-DBS's default branch at that moment -- a real reproducibility
% risk for anything relying on OSS-DBS's PAM behavior staying stable.
%
% This function instead creates a completely separate, distinctly-named
% environment (via `mamba env create --prefix`, not through Lead-DBS's
% named-environment registry), pinned to the StimFit branch. It is never
% touched by ea_checkOSSDBSInstallv2 or any Lead-DBS version-bump logic,
% and lives entirely under StimFit_v2's own control.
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
    % Env exists -- still verify the numerics packages, since an env created
    % before the 2026-08-11 fix (or by a plain yml build) carries the broken
    % ngsolve. Cheap: a filesystem glob, no subprocess.
    ensure_numerics(envPath, pythonExe);
    return;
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

ensure_numerics(envPath, pythonExe);

system([mamba, ' clean -tpyq']);
fprintf('Dedicated OSS-DBS environment (StimFit branch) ready at %s\n', envPath);
end


function ensure_numerics(envPath, pythonExe)
% Force the FEM/geometry stack to the versions that actually compute correct
% results, overriding the (stale, broken) pin the ossdbs commit itself
% declares.
%
% WHY THIS EXISTS
% ---------------
% The pinned ossdbs commit declares `Requires-Dist: ngsolve==6.2.2307`. That
% ngsolve build (July 2023) has BROKEN VECTORIZED POINT EVALUATION: bulk-
% evaluating a CoefficientFunction at an array of points returns the FIRST
% point's value replicated across every point, and vector fields come back
% with identical x/y/z components. It raises no error -- it silently returns
% plausible-looking, wrong numbers.
%
% Observed consequence (2026-08-10, Linux workstation): OSS-DBS's
% E_field_Lattice.csv came out spatially CONSTANT (all ~357k sample points
% identical, x-field==y-field==z-field), so every c0N_a*_efield_*.mat was a
% uniform field, the fiber surrogate saw constant input, and PAM reported 0%
% axon activation for every contact and amplitude. The FEM solve itself was
% healthy (per-contact VTA volumes differed correctly) -- only the point-
% sampling export was corrupted, which is why nothing crashed and the failure
% went unnoticed until the e-field values were inspected directly.
%
% 6.2.2601 evaluates correctly, and is what the known-good Windows production
% workstation runs. Verified 2026-08-11: after this fix a freshly computed
% e-field matches that workstation's reference at correlation 0.9995.
% (numpy is NOT implicated -- both machines run numpy 2.4.6.)
%
% WHY NOT IN THE YML
% ------------------
% pip refuses `ngsolve==6.2.2601` alongside ossdbs's `ngsolve==6.2.2307` with
% ResolutionImpossible, which aborts the entire env creation (verified
% 2026-08-11). Hence a post-creation `--no-deps` install, which bypasses the
% conflicting requirement while leaving every other dependency as resolved.

% numpy is pinned too, even though it is not itself broken: ngsolve ships as
% a COMPILED extension and is therefore ABI-coupled to numpy. Direct evidence
% from 2026-08-10/11 on this machine:
%     ngsolve 6.2.2307 + numpy 1.26.4 -> bulk point evaluation HEALTHY
%     ngsolve 6.2.2307 + numpy 2.4.6  -> bulk point evaluation BROKEN
% i.e. the same ngsolve build silently changes behaviour with the numpy
% version. Nothing in the dependency chain constrains numpy (ossdbs does not,
% and ngsolve's own wheel declares no numpy requirement at all), so a fresh
% install months from now could pair 6.2.2601 with a numpy that breaks it the
% same way. 2.4.6 is the version running on BOTH verified-good workstations.
REQUIRED = { ...
    'ngsolve',       '6.2.2601'; ...
    'netgen-mesher', '6.2.2601'; ...
    'netgen-occt',   '7.8.1'; ...
    'numpy',         '2.4.6'};

if ispc
    sitePkgs = fullfile(envPath, 'Lib', 'site-packages');
else
    d = dir(fullfile(envPath, 'lib', 'python*'));
    d = d([d.isdir]);
    if isempty(d)
        return;  % nothing to check yet
    end
    sitePkgs = fullfile(d(1).folder, d(1).name, 'site-packages');
end

needsFix = false;
for i = 1:size(REQUIRED, 1)
    pkg = REQUIRED{i, 1};
    want = REQUIRED{i, 2};
    % dist-info dirs normalise '-' to '_'
    pattern = [strrep(pkg, '-', '_'), '-*.dist-info'];
    hits = dir(fullfile(sitePkgs, pattern));
    if isempty(hits)
        needsFix = true;
        break;
    end
    tok = regexp(hits(1).name, '-([^-]+)\.dist-info$', 'tokens', 'once');
    if isempty(tok) || ~strcmp(tok{1}, want)
        needsFix = true;
        break;
    end
end

if ~needsFix
    return;
end

fprintf(['Applying StimFit numerics pin to OSS-DBS environment ' ...
         '(ngsolve/netgen 6.2.2601, netgen-occt 7.8.1) ...\n']);
spec = '';
for i = 1:size(REQUIRED, 1)
    spec = [spec, ' "', REQUIRED{i, 1}, '==', REQUIRED{i, 2}, '"']; %#ok<AGROW>
end
cmd = [ea_path_helper(pythonExe), ' -m pip install --no-deps --quiet', spec];
[status, cmdout] = system(cmd);
if status
    error('ensure_stimfit_ossdbs_env:numerics_pin_failed', ...
        ['Failed to apply the StimFit numerics pin to %s.\n' ...
         'Without it, OSS-DBS silently produces spatially constant ' ...
         'e-fields (see comments in this file).\n%s'], envPath, cmdout);
end
fprintf('Numerics pin applied.\n');
end
