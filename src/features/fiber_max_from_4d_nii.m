function fiber_max = fiber_max_from_4d_nii(nii_file, segs_native, unitScale)
% FIBER_MAX_FROM_4D_NII  Per-fibre peak field magnitude per PLIC segment from
% a Lead-DBS/OSS-DBS 4D E-field export.
%
%   fiber_max = fiber_max_from_4d_nii(nii_file, segs_native)
%   fiber_max = fiber_max_from_4d_nii(nii_file, segs_native, unitScale)
%
%   nii_file    - sub-<id>_sim-4D_efield_model-ossdbs_hemi-<R|L>.nii:
%                 [71 x 71 x 71 x 3] Ex/Ey/Ez, stored as int16 with
%                 scl_slope in the header (niftiread does NOT apply it; done
%                 here). Written by Lead-DBS ea_get_4Dfield_from_csv from
%                 OSS-DBS's E_field_Lattice.csv, which is in V/mm (OSS-DBS
%                 point_model.py scales only its own NIfTI export to V/m).
%   segs_native - {1 x nSeg} native-space fibres [N x 4] (x, y, z, fiberID),
%                 in the same native space as nii_file (pre-brainshift).
%   unitScale   - factor applied to the stored components before the cap
%                 (default 1). Use 1000 for a Lead-DBS single-stimulation
%                 solve at 1.0 mA (V/mm -> V/m); use 1 for the training-time
%                 StimSets per-contact exports (_desc-C<k>.nii), whose 1 A
%                 unit solutions in V/mm are numerically V/m at 1.0 mA.
%
%   Returns fiber_max [nSeg x 100] in V/m: for every fibre the maximum
%   magnitude over its sample points that fall inside the volume, sampled at
%   the nearest voxel (round of the 0-based voxel coordinate). Fibres with no
%   in-volume point get 0.
%
%   Cap: ea_get_4Dfield_from_csv clips every component above 1000 (positive
%   side only, before int16 quantisation). For the training exports that
%   clip acted at 1000 V/m; it is re-applied here after unitScale so that a
%   1.0 mA solve read in V/mm reproduces the training convention (idempotent
%   on files that were already capped).
%
% Provenance: CapsPAM src/mapping/efield_fiber_max_gmfixed.m (training
% feature extraction for the SPM postop fields), without its V/mm conversion:
% CapsPAM multiplied the V/mm output back by 1000, so the training features
% are in V/m, as returned here directly. The voxel lookup is done in the
% class of the fibre coordinates (single for the cached PLIC segments), as
% in CapsPAM; promoting to double changes the rounding of fibres on a .5
% voxel boundary and with it the training-time fiber_max (verified).

if nargin < 3 || isempty(unitScale), unitScale = 1; end
CAP_VM = 1000;                                                % Lead-DBS ea_get_4Dfield_from_csv

info = niftiinfo(nii_file);
img  = niftiread(nii_file);
assert(ndims(img) == 4 && size(img, 4) == 3, 'expected a 4D file with 3 field components: %s', nii_file);
aff    = info.Transform.T';
invaff = inv(aff);
slope  = double(info.raw.scl_slope);
if ~isfinite(slope) || slope == 0, slope = 1; end           % NIfTI: 0 means unscaled
inter  = double(info.raw.scl_inter);
if ~isfinite(inter), inter = 0; end
E = (slope * double(img) + inter) * unitScale;
E(E > CAP_VM) = CAP_VM;                                      % same one-sided clip as Lead-DBS
mag3 = sqrt(E(:,:,:,1).^2 + E(:,:,:,2).^2 + E(:,:,:,3).^2);
sz   = size(mag3);

nSeg = numel(segs_native);
fiber_max = zeros(nSeg, 100);
for k = 1:nSeg
    fibs = segs_native{k};                                      % native class, see header
    n = size(fibs, 1);
    vox = (invaff * [fibs(:, 1:3)'; ones(1, n)])';            % 0-based voxel coordinates
    vox = round(vox(:, 1:3));
    inb = all(vox >= 0, 2) & vox(:,1) < sz(1) & vox(:,2) < sz(2) & vox(:,3) < sz(3);
    vals = nan(n, 1);
    lin  = sub2ind(sz, vox(inb,1)+1, vox(inb,2)+1, vox(inb,3)+1);
    vals(inb) = mag3(lin);
    fiberID = double(fibs(:, 4));
    for id = 1:100
        v = vals(fiberID == id);
        v = v(~isnan(v));
        if ~isempty(v), fiber_max(k, id) = double(max(v)); end
    end
end
end
