function segs_native = warp_plic_segments_to_native(patientDir, side, force)
% WARP_PLIC_SEGMENTS_TO_NATIVE  Warp the ten bundled PLIC_Sahin2026 segments
% of one side from MNI into the patient's native space, cached per segment.
%
%   segs_native = warp_plic_segments_to_native(patientDir, side)
%   segs_native = warp_plic_segments_to_native(patientDir, side, force)
%
% Returns {1 x 10} in NATURAL order: segs_native{k} is Seg_<roman k>_<side>
% warped to native, [N x 4] (x, y, z, fiberID with fiberID 1..100).
%
% Provenance (vendored from CapsPAM, Roediger 2026):
%   src/mapping/warp_all_plic_segments_to_native.m  (batched warp + cache)
%   StimFit's warp_tracts_to_native.m   (ea_map_coords call)
% The cache layout and file schema are CapsPAM's, so caches written by the
% training pipeline are reused unchanged:
%   <patientDir>/miscellaneous/invnorm_sahin_cst/<lh|rh>/CSTd_<k>.mat
% with CapsPAM's CSTd numbering CSTd_k == Seg_(11-k) (the bundled
% Seg_X_right.mat is byte-identical to CapsPAM's CSTd_1_right.mat).
%
% Space: ea_map_coords with '<patientDir>/forwardTransform' maps MNI mm to
% the PRE-brainshift-correction native space, which is the space of
% reco.scrf.coords_mm and of the native OSS-DBS field files. Do not mix with
% reco.native.coords_mm (post-correction).
%
% Lead-DBS functions used: ea_space, ea_get_affine, ea_map_coords.

if nargin < 3 || isempty(force), force = false; end
side = lower(char(string(side)));
switch side
    case 'left',  hemDir = 'lh';
    case 'right', hemDir = 'rh';
    otherwise, error('warp_plic_segments_to_native:badSide', 'side must be ''left'' or ''right''.');
end

romans = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};
cacheDir   = fullfile(patientDir, 'miscellaneous', 'invnorm_sahin_cst', hemDir);
cacheFiles = arrayfun(@(k) fullfile(cacheDir, sprintf('CSTd_%d.mat', 11 - k)), 1:10, 'UniformOutput', false);

if ~force && all(cellfun(@isfile, cacheFiles))
    segs_native = cell(1, 10);
    for k = 1:10
        c = load(cacheFiles{k}, 'fibers');
        segs_native{k} = c.fibers(:, 1:4);     % native class (single), as CapsPAM stores and uses it
    end
    return
end

% Bundled MNI connectome (repo/connectome/PLIC_Sahin2026/Seg_<roman>_<side>.mat).
here     = fileparts(mfilename('fullpath'));
repoRoot = fileparts(fileparts(here));
mniDir   = fullfile(repoRoot, 'connectome', 'PLIC_Sahin2026');
srcs = cell(1, 10); allFibers = []; segTag = [];
for k = 1:10
    f = fullfile(mniDir, sprintf('Seg_%s_%s.mat', romans{k}, side));
    assert(isfile(f), 'warp_plic_segments_to_native:missing', 'Bundled segment missing: %s', f);
    srcs{k} = load(f);
    % Keep the connectome's own class (single). CapsPAM warped and sampled
    % the training features in single precision; promoting to double here
    % would flip the nearest voxel for the occasional fibre sitting on a .5
    % boundary (verified on the reference reconstruction: 1 of 1000 fibres per file).
    fib = srcs{k}.fibers(:, 1:4);
    allFibers = [allFibers; fib];                              %#ok<AGROW>
    segTag    = [segTag; repmat(k, size(fib, 1), 1)];          %#ok<AGROW>
end

% One batched warp (the 10 segments are a disjoint partition of 1000 streamlines).
mni_ref = [ea_space, 't2.nii'];
aff     = ea_get_affine(mni_ref);
vx      = aff \ [allFibers(:, 1:3)'; ones(1, size(allFibers, 1))];
stub    = [char(patientDir), filesep, 'forwardTransform'];
coords_native = ea_map_coords(vx, mni_ref, stub)';
fibers_native_all = [coords_native(:, 1:3), allFibers(:, 4)];

if ~isfolder(cacheDir), mkdir(cacheDir); end
segs_native = cell(1, 10);
for k = 1:10
    out = srcs{k};
    out.fibers = fibers_native_all(segTag == k, :);
    save(cacheFiles{k}, '-struct', 'out');
    segs_native{k} = out.fibers;
end
end
