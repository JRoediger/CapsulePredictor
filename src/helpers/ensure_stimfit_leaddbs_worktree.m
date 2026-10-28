function worktreeRoot = ensure_stimfit_leaddbs_worktree()
% ENSURE_STIMFIT_LEADDBS_WORKTREE  Create (if needed) and verify a pinned,
% isolated Lead-DBS checkout via `git worktree`, independent of whatever
% state the user's everyday/shared Lead-DBS install is in.
%
% Why this exists: StimFit's OSS-DBS/PAM pipeline calls directly into
% Lead-DBS's MATLAB code (ea_genvat_butenko and everything it touches).
% That shared install can silently drift -- an uncommitted local edit, a
% branch switch for an unrelated experiment -- with zero signal until a
% simulation fails or (worse) silently produces wrong results. We hit
% exactly this in 2026-07: an uncommitted, forgotten
% `settings.prob_PAM = 0` hack in the shared ea_genvat_butenko.m silently
% disabled the probabilistic PAM diameter sweep for over a month.
%
% This function maintains a SEPARATE working directory (via `git
% worktree`, so no duplicate multi-GB clone -- it shares the same git
% object store as the live install) pinned to PINNED_COMMIT, the known-
% good Lead-DBS state as of the 2026-05-03 CapsulePredictor smoke test. It
% verifies on every call that this worktree is still exactly at that
% commit with no local modifications, and self-heals (hard reset + clean)
% if it ever finds drift, printing a loud warning so drift is never
% silent again.
%
% Output
%   worktreeRoot - absolute path to the pinned worktree's root folder.
%                  Callers should use scoped_leaddbs_worktree_path.m
%                  rather than calling this directly, unless they need
%                  the raw path for some other reason.
%
% Verification (git status/rev-parse/hard-link sync) costs ~1.2s and is
% skipped after the first successful call within a MATLAB session -- the
% shared install cannot drift again mid-session, so repeat verification
% within one session is pure overhead. A fresh MATLAB session (a new
% `persistent`) always re-verifies from scratch, preserving the original
% drift-detection guarantee across sessions.
persistent verifiedRoot
if ~isempty(verifiedRoot) && isfolder(verifiedRoot)
    worktreeRoot = verifiedRoot;
    return
end

PINNED_COMMIT = '89ff5606c8c9225485fdedf9d7744ebc64539ee4';  % 2026-05-03 known-good state

% Resolve the LIVE install's root before any path-scoping is active (this
% function always runs prior to addpath(...,'-begin') in
% scoped_leaddbs_worktree_path.m, so ea_getearoot() still correctly
% resolves to the live install here).
liveRoot = ea_getearoot();
liveRoot = strip(liveRoot, 'right', filesep);

homeDir = getenv('USERPROFILE');
if isempty(homeDir)
    homeDir = char(java.lang.System.getProperty('user.home'));
end
worktreeRoot = fullfile(homeDir, '.leaddbs', 'leaddbs-pinned-stimfit');

if ~isfolder(worktreeRoot)
    fprintf('Creating pinned Lead-DBS worktree at %s (commit %s) ...\n', worktreeRoot, PINNED_COMMIT);
    parentDir = fileparts(worktreeRoot);
    if ~isfolder(parentDir)
        mkdir(parentDir);
    end
    [status, cmdout] = system(sprintf('git -C "%s" worktree add "%s" %s', liveRoot, worktreeRoot, PINNED_COMMIT));
    if status
        error('ensure_stimfit_leaddbs_worktree:create_failed', ...
            'Failed to create pinned Lead-DBS worktree:\n%s', cmdout);
    end
    fprintf('Pinned Lead-DBS worktree ready at %s\n', worktreeRoot);
end

% Verify (and self-heal) integrity: exact pinned commit, no local edits.
% Compiled platform-specific MEX binaries (*.mexa64, *.mexmaci64, ...) are
% EXCLUDED from this check: each platform must compile its own from the
% pinned .c source, so they will always differ from whatever single
% snapshot got committed (typically Windows .mexw64, from the original
% workstation) -- treating that as "drift" caused every fresh compile to
% get wiped by the very next verify call, forcing Lead-DBS's own on-the-fly
% recompile-or-warn fallback (ea_write_vta_nii.m) to run every time, which
% isn't guaranteed to succeed in every calling context. See
% project_stimfit_linux_workstation_inventory memory, 2026-08-10.
MEX_PATTERN = '\.mex\w*$';
[~, headOut]   = system(sprintf('git -C "%s" rev-parse HEAD', worktreeRoot));
[~, rawStatus] = system(sprintf('git -C "%s" status --porcelain', worktreeRoot));
headOut = strtrim(headOut);

statusLines = strsplit(strtrim(rawStatus), newline);
statusLines = statusLines(~cellfun(@isempty, statusLines));
isMexLine = cellfun(@(l) ~isempty(regexp(l, MEX_PATTERN, 'once')), statusLines);
realDriftLines = statusLines(~isMexLine);

driftDetected = ~strcmpi(headOut, PINNED_COMMIT) || ~isempty(realDriftLines);

if driftDetected
    if isempty(realDriftLines)
        statusDesc = '(clean aside from platform MEX binaries, but wrong commit)';
    else
        statusDesc = strjoin(realDriftLines, newline);
    end
    warning('ensure_stimfit_leaddbs_worktree:drift_detected', ...
        ['Pinned Lead-DBS worktree at %s has drifted from the expected ' ...
         'commit %s (found HEAD=%s). Status:\n%s\nResetting it back into place.'], ...
        worktreeRoot, PINNED_COMMIT, headOut, statusDesc);

    % Preserve any already-compiled MEX binaries across the reset -- they
    % are legitimate per-platform build artifacts, not drift, and losing
    % them here would force an unnecessary recompile on the very next call.
    [~, mexListRaw] = system(sprintf( ...
        'find "%s" -type f -regex ".*\\.mex[a-zA-Z0-9]*"', worktreeRoot));
    mexFiles = strsplit(strtrim(mexListRaw), newline);
    mexFiles = mexFiles(~cellfun(@isempty, mexFiles));
    mexBackupDir = tempname;
    for i = 1:numel(mexFiles)
        relPath = erase(mexFiles{i}, [worktreeRoot, filesep]);
        backupPath = fullfile(mexBackupDir, relPath);
        if ~isfolder(fileparts(backupPath))
            mkdir(fileparts(backupPath));
        end
        copyfile(mexFiles{i}, backupPath);
    end

    system(sprintf('git -C "%s" reset --hard %s', worktreeRoot, PINNED_COMMIT));
    system(sprintf('git -C "%s" clean -fd', worktreeRoot));

    for i = 1:numel(mexFiles)
        relPath = erase(mexFiles{i}, [worktreeRoot, filesep]);
        backupPath = fullfile(mexBackupDir, relPath);
        if isfile(backupPath)
            copyfile(backupPath, mexFiles{i});
        end
    end
    if isfolder(mexBackupDir)
        rmdir(mexBackupDir, 's');
    end
end

% Sync runtime/gitignored data (templates, connectomes, atlases, electrode
% model meshes, etc.) the worktree can't get from git. Lead-DBS's
% .gitignore blanket-excludes *.mat/*.nii/*.nii.gz/*.json repo-wide plus
% connectomes/ entirely -- ~4600 files, ~35 GB on a typical install -- so
% a fresh worktree checkout has none of it regardless of which commit is
% pinned. This data isn't part of what we're pinning for reproducibility
% (git doesn't version it either way, so there's nothing to drift); it's
% static reference data the live install already has. templates/ mixes
% tracked (electrode models) and ignored (space/atlas) files at every
% level, so there's no safe wholesale-folder shortcut -- sync per file.
% Hard-link rather than copy: instant, no extra disk space, safe since
% both paths are on the same drive.
[~, ignoredList] = system(sprintf('git -C "%s" ls-files --others --ignored --exclude-standard', liveRoot));
ignoredFiles = strsplit(strtrim(ignoredList), newline);
ignoredFiles = ignoredFiles(~cellfun(@isempty, ignoredFiles));

if ispc
    linkScriptPath = [tempname, '.bat'];
    fid = fopen(linkScriptPath, 'w');
    fprintf(fid, '@echo off\n');
else
    linkScriptPath = [tempname, '.sh'];
    fid = fopen(linkScriptPath, 'w');
    fprintf(fid, '#!/bin/sh\n');
end
nLinked = 0;
for i = 1:numel(ignoredFiles)
    relPath = strrep(ignoredFiles{i}, '/', filesep);
    srcPath = fullfile(liveRoot, relPath);
    dstPath = fullfile(worktreeRoot, relPath);
    if ~isfile(dstPath)
        dstDir = fileparts(dstPath);
        if ~isfolder(dstDir)
            mkdir(dstDir);
        end
        if ispc
            fprintf(fid, 'mklink /H "%s" "%s" >nul\n', dstPath, srcPath);
        else
            % Symlink, not hard link: worktreeRoot (~/.leaddbs/...) and
            % liveRoot (wherever the live install sits) aren't guaranteed
            % to be on the same filesystem/device, and hard links can't
            % cross that boundary (EXDEV) -- a symlink has no such
            % restriction and still avoids duplicating the ~35GB of data.
            fprintf(fid, 'ln -sf "%s" "%s"\n', srcPath, dstPath);
        end
        nLinked = nLinked + 1;
    end
end
fclose(fid);

if nLinked > 0
    fprintf('Hard-linking %d gitignored data file(s) into pinned worktree (one-time)...\n', nLinked);
    if ispc
        system(['"', linkScriptPath, '"']);
    else
        system(['sh "', linkScriptPath, '"']);
    end
end
delete(linkScriptPath);

verifiedRoot = worktreeRoot;
end
