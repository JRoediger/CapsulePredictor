function cleanupObj = scoped_leaddbs_worktree_path()
% SCOPED_LEADDBS_WORKTREE_PATH  Temporarily shadow the live, shared
% Lead-DBS install with the pinned worktree (see
% ensure_stimfit_leaddbs_worktree.m) for the duration of the caller's
% scope. The original MATLAB path is restored automatically when the
% returned cleanup object is cleared or goes out of scope.
%
% Usage -- hold the returned object in a variable for as long as the
% pinned worktree needs to be active (typically: right before calling
% into Lead-DBS/OSS-DBS functions, through to when that call returns):
%
%   cleanupObj = scoped_leaddbs_worktree_path(); %#ok<NASGU>
%   runStatus = ea_genvat_butenko(S, options);
%   % path is restored automatically once cleanupObj is cleared (e.g. at
%   % the end of the enclosing function).

worktreeRoot = ensure_stimfit_leaddbs_worktree();
oldPath = path();
addpath(genpath(worktreeRoot), '-begin');
rehash('path');
cleanupObj = onCleanup(@() restorePath(oldPath));
end

function restorePath(oldPath)
path(oldPath);
rehash('path');
end
