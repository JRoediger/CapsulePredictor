function [connName, boundaries] = create_merged_tract_connectome(segRomanList, cfgLabel)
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
boundaries = merge_tract_connectome_files(segRomanList, 'right', fullfile(destDir, [combinedName, '_right.mat']));
merge_tract_connectome_files(segRomanList, 'left', fullfile(destDir, [combinedName, '_left.mat']));

fprintf('Merged connectome "%s" ready: 1 combined file per side (%d source tracts merged)\n', connName, numel(segRomanList));
end
