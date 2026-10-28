function [connName, boundaries, connFiles] = create_merged_tract_connectome(segRomanList, cfgLabel)
% create_merged_tract_connectome  Build a connectome folder containing ONE
% combined tract file per hemisphere (instead of one file per segment), so
% OSS-DBS processes all constituent tracts as a single "projection" (one
% NEURON pass) rather than sequentially per tract.
%
% Inputs
%   segRomanList - cell array of roman-numeral segment names, e.g. {'V','VIII'}
%   cfgLabel     - short label for the folder/file name
%
% Output
%   connName    - connectome name for options.prefs.machine.vatsettings.butenko_connectome
%   boundaries  - struct array from merge_tract_connectome_files.m (right side),
%                 tracking which streamline-ID range in the merged file
%                 belongs to which original tract
%   connFiles   - struct with fields .left/.right holding the ABSOLUTE path of
%                 each merged file actually written. Callers that need to load
%                 a merged file must use this rather than rebuilding the path
%                 themselves: where the files land depends on prefs.lc.datadir
%                 (see below), so any independently-constructed path is a guess.
%                 stimfit_main.m used to guess -- it looked inside the pinned
%                 Lead-DBS worktree, which is not where these are written, so
%                 its load() threw for any patient without a cached
%                 tract_coords_native_*.mat.
%
% Cheap to call unconditionally: merge_tract_connectome_files short-circuits
% on an existing output file, so a repeat call is two small loads.

connName = ['PLIC_Sahin2026_merged_', cfgLabel];
% ea_prepare_fibers.m finds Multi-Tract connectomes via
% ea_getconnectomebase('dmri_multitract'), which resolves to
% prefs.lc.datadir if set -- NOT necessarily the pinned Lead-DBS
% worktree's own connectomes/ folder. Writing here (rather than inside
% the worktree) keeps the merge step aligned with wherever this
% machine's Lead-DBS is actually configured to look, regardless of
% prefs.lc.datadir's value.
destDir = fullfile(ea_getconnectomebase('dmri_multitract'), connName);
if ~isfolder(destDir)
    mkdir(destDir);
end

combinedName = ['Combined_', cfgLabel];
connFiles = struct( ...
    'right', fullfile(destDir, [combinedName, '_right.mat']), ...
    'left',  fullfile(destDir, [combinedName, '_left.mat']));

boundaries = merge_tract_connectome_files(segRomanList, 'right', connFiles.right);
merge_tract_connectome_files(segRomanList, 'left', connFiles.left);

fprintf('Merged connectome "%s" ready: 1 combined file per side (%d source tracts merged)\n', connName, numel(segRomanList));
end
