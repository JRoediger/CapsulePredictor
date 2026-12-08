function targetDir = ensure_connectome_installed()
% ENSURE_CONNECTOME_INSTALLED  Copy bundled PLIC_Sahin2026 into Lead-DBS.
%
% On first launch the bundled `connectome/PLIC_Sahin2026/` folder is copied
% to `<connectome folder>/dMRI_MultiTract/PLIC_Sahin2026/` so OSS-DBS can
% find it. The connectome folder is Lead-DBS's (`ea_getconnectomebase`):
% `prefs.lc.datadir` when set, otherwise `<leaddbs>/connectomes/`. On subsequent launches the function is a fast no-op (it just
% confirms the destination already exists).
%
% Returns the target install path (absolute).
%
% Errors only if Lead-DBS isn't on the path (`ea_getearoot` not found) or
% if the target parent is not writable.

leaddbsRoot = ea_getearoot();
if isempty(leaddbsRoot) || ~isfolder(leaddbsRoot)
    error('CapsulePredictor:noLeadDBS', ...
        ['Could not locate Lead-DBS via ea_getearoot. Make sure Lead-DBS ' ...
         'is installed and on the MATLAB path before calling capsulePredictor.']);
end

targetParent = strip(ea_getconnectomebase('dmri_multitract'), 'right', filesep);   % where OSS-DBS reads Multi-Tract connectomes
targetDir    = fullfile(targetParent, 'PLIC_Sahin2026');

% Already installed? Cheap sanity-check by counting segment files.
if isfolder(targetDir)
    n = numel(dir(fullfile(targetDir, 'Seg_*.mat')));
    if n >= 20
        return
    end
    % Partial install: warn + reinstall to be safe.
    fprintf('CapsulePredictor: %s exists but only contains %d/20 segments — reinstalling.\n', ...
        targetDir, n);
end

% Locate bundled source (this file is in <toolbox>/src/helpers/, repo root
% is two levels up).
helperDir = fileparts(mfilename('fullpath'));
repoRoot  = fileparts(fileparts(helperDir));
bundled   = fullfile(repoRoot, 'connectome', 'PLIC_Sahin2026');
if ~isfolder(bundled)
    error('CapsulePredictor:noBundle', ...
        ['Bundled connectome not found at %s. Re-clone the repository or ' ...
         'fetch the missing files.'], bundled);
end

% Make sure the destination parent exists; mkdir is a no-op if it does.
if ~isfolder(targetParent)
    [ok, msg] = mkdir(targetParent);
    if ~ok
        error('CapsulePredictor:mkdirFailed', ...
            'Could not create %s: %s', targetParent, msg);
    end
end

fprintf('CapsulePredictor: installing PLIC_Sahin2026 connectome to %s ...\n', targetDir);
[ok, msg] = copyfile(bundled, targetDir, 'f');
if ~ok
    error('CapsulePredictor:copyFailed', ...
        'Could not copy connectome to %s: %s\nIs the Lead-DBS connectome folder writable?', ...
        targetDir, msg);
end
fprintf('CapsulePredictor: connectome installed.\n');
end
