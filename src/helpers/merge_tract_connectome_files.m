function boundaries = merge_tract_connectome_files(segRomanList, side, outFile)
% merge_tract_connectome_files  Combine multiple PLIC_Sahin2026 tract
% connectome files into ONE file, so OSS-DBS treats them as a single
% "projection" (one combined NEURON pass) instead of processing each tract
% sequentially. See axon_models.py: `self.projection_names` is one entry
% per input .mat file -- concatenating tracts into one file collapses this
% to one entry, one pass.
%
% File format (verified against a real Seg_V_right.mat):
%   fibers  - (N x 4) all streamline points concatenated, cols 1-3 = xyz;
%             col 4 is the per-source-file streamline ID (1-indexed,
%             restarting at 1 in each source file) and MUST be renumbered
%             with a per-tract offset when merging -- ea_filterfiber_stim.m
%             uses this column directly (before Lead-DBS's own downstream
%             repelem-based renumbering), so colliding IDs across merged
%             tracts get silently collapsed by its unique(...,'stable') call.
%   idx     - (nStreamlines x 1) point-count per streamline; sum(idx) ==
%             size(fibers,1). Concatenating idx in order preserves each
%             source tract's streamline boundaries.
%   fourindex, ea_fibformat, mirrored - scalar/short metadata, copied from
%             the first source file (consistent across same-connectome,
%             same-hemisphere tract files).
%
% Inputs
%   segRomanList - cell array of roman-numeral segment names, e.g. {'V','VIII'}
%   side         - 'left' or 'right'
%   outFile      - path to write the merged .mat file
%
% Output
%   boundaries - struct array, one per source tract, with fields:
%                  .tract      - roman-numeral name
%                  .nStreamlines - number of streamlines (idx entries) contributed
%                  .startIdx, .endIdx - inclusive 1-based range in the
%                     merged idx/streamline ordering that this tract occupies

% Idempotent: skip the merge entirely if outFile already exists (source
% tract files are static, so a same-inputs merge is always deterministic)
% -- avoids reloading/re-merging/re-saving on every call, which was
% happening repeatedly per stimfit_main run (build_options_for_pam_reduced
% plus stimfit_main's own tract-warp step both call this indirectly).
% boundaries is saved alongside fibers/idx specifically so it can be
% returned here without recomputation.
if isfile(outFile)
    s = load(outFile, 'boundaries');
    if isfield(s, 'boundaries')
        boundaries = s.boundaries;
        return
    end
    % pre-existing merged file predates this caching fix (no saved
    % boundaries) -- fall through and rebuild once to add it
end

% Reverted to the full 100-fiber master (2026-07-13): downsampling's
% speedup was small relative to merging, and using the full-fiber tracts
% avoids a train/inference mismatch against the precomputed PAM training
% matrix (which was built from 100-fiber tracts). PLIC_Sahin2026_ds50
% (see downsample_tract_file.m) remains available if needed later.
% The source tract files ship in this same repo
% (<root>/connectome/PLIC_Sahin2026), so derive the root from this file's
% own location -- no lookup, no configuration. (While this function lived
% in CapsPAM it had to hunt for CapsulePredictor via STIMFIT_CAPSULEPREDICTOR
% or which('run_capsule_pipeline'); before that it was a fixed
% 'C:\Users\<user>\.leaddbs\...' path embedding a Windows username.)
capsPredictorRoot = fileparts(fileparts(fileparts(mfilename('fullpath'))));  % <root>/src/helpers/this.m
masterDir = fullfile(capsPredictorRoot, 'connectome', 'PLIC_Sahin2026');
if ~isfolder(masterDir)
    error('merge_tract_connectome_files:masterDirMissing', ...
        'Expected source tract folder does not exist: %s', masterDir);
end

allFibers = [];
allIdx = [];
boundaries = struct('tract', {}, 'nStreamlines', {}, 'startIdx', {}, 'endIdx', {});
cursor = 0;
refMeta = [];

for i = 1:numel(segRomanList)
    seg = segRomanList{i};
    fname = sprintf('Seg_%s_%s.mat', seg, side);
    src = fullfile(masterDir, fname);
    if ~isfile(src)
        error('merge_tract_connectome_files:missing', 'Source file not found: %s', src);
    end
    s = load(src);
    assert(sum(s.idx) == size(s.fibers,1), 'merge:format', ...
        'Unexpected format in %s: sum(idx) ~= size(fibers,1)', fname);

    if isempty(refMeta)
        refMeta = struct('fourindex', s.fourindex, 'ea_fibformat', s.ea_fibformat, 'mirrored', s.mirrored);
    end

    % IMPORTANT: ea_filterfiber_stim.m (Lead-DBS) runs BEFORE the
    % downstream repelem-based streamline-ID renumbering in
    % ea_prepare_fibers.m, and uses fibers(:,4) directly for its
    % unique(...,'stable') / ismember(...) ROI-filtering logic. Each
    % source tract file independently numbers its own streamlines
    % starting at 1, so naively concatenating fibers(:,4) as-is causes ID
    % collisions across tracts (tract A's streamline "1" collides with
    % tract B's streamline "1"), which unique() silently collapses --
    % verified empirically: a naive V+VIII merge dropped all of VIII's
    % streamlines entirely (100/200 seeded axons, all from V). Renumber
    % column 4 with a per-tract offset so IDs are globally unique.
    s.fibers(:,4) = s.fibers(:,4) + cursor;

    allFibers = [allFibers; s.fibers]; %#ok<AGROW>
    allIdx = [allIdx; s.idx]; %#ok<AGROW>

    n = numel(s.idx);
    boundaries(end+1) = struct('tract', seg, 'nStreamlines', n, ...
        'startIdx', cursor+1, 'endIdx', cursor+n); %#ok<AGROW>
    cursor = cursor + n;
end

fibers = allFibers;
idx = allIdx;
fourindex = refMeta.fourindex;
ea_fibformat = refMeta.ea_fibformat;
mirrored = refMeta.mirrored;

outDir = fileparts(outFile);
if ~isempty(outDir) && ~isfolder(outDir)
    mkdir(outDir);
end
% Write under a temporary name and rename: another MATLAB (the background self-test) may read the
% file at the same time and must never see it half-written.
tmpFile = sprintf('%s.tmp%06d.mat', outFile, randi(999999));
save(tmpFile, 'fibers', 'idx', 'fourindex', 'ea_fibformat', 'mirrored', 'boundaries', '-v7.3');
movefile(tmpFile, outFile, 'f');

fprintf('Merged %d tracts (%s) into %s: %d total streamlines, %d total points\n', ...
    numel(segRomanList), strjoin(segRomanList, ','), outFile, cursor, size(allFibers,1));
end
