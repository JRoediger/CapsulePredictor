function [subjDir, map] = capsule_phantom_subject(rootDir)
% CAPSULE_PHANTOM_SUBJECT  Build the synthetic Lead-DBS subject used by the default end-to-end
% self-test. Everything is generated from Lead-DBS's own MNI152NLin2009bAsym template files on the
% user's machine: no patient data, nothing shipped with CapsulePredictor.
%
%   subjDir        = capsule_phantom_subject(rootDir)
%   [subjDir, map] = capsule_phantom_subject(rootDir)   map.phi / map.phiInv: the analytic MNI <-> native maps
%
% rootDir becomes a BIDS dataset root (deleted first if it exists); the subject is
% <rootDir>/derivatives/leaddbs/sub-phantom (~265 MB, ~25 s).
%
% Design (phantom version 1, see capsule_selftest_plan):
%   native space  = MNI deformed by a fixed analytic map
%                   phi(p) = A (p - c) + c + t + sum_k a_k exp(-|p - m_k|^2 / (2 s_k^2)):
%                   3-5 deg tilt, 3-4 % anisotropic scale, scanner offset, three broad (s = 25 mm)
%                   2-3 mm bumps around the basal ganglia, and two tight (s = 4-5 mm) 1.5-2 mm bumps in
%                   the target region itself (between the electrode and the internal capsule, and below
%                   the STN), so the deformation is non-linear on the millimetre scale of the
%                   electrode-capsule distances. Largest displacement gradient ~0.3 (no folding: the
%                   Jacobian determinant stays > 0.6). The warp path (ea_map_coords with the subject's
%                   forwardTransform) is therefore exercised with a non-trivial, locally non-linear map.
%   transforms    = both directions written as SPM-style deformations (absolute coordinates) and
%                   converted with Lead-DBS's ea_spm_fwd_displacement_field_to_ants, the converter it uses
%                   for its own SPM normalisations; normalisation method recorded as ANTs.
%   anchor + masks= template T1 and c1/c2/c3 tissue masks resampled into native space with ANTs through
%                   the same inverse file Lead-DBS reads (so SPM segmentation is skipped, as for any
%                   subject whose masks exist).
%   electrodes    = bilateral Medtronic B33005 placed DIRECTLY in native space (as a surgeon's lead in
%                   a real patient), at fixed native coordinates: where the affine part of the map alone
%                   would put MNI (+-11, -15, -8), i.e. without the local non-linear bending. The PLIC
%                   tract does get the full warp, so the contact-to-capsule geometry in native space
%                   differs from MNI (as in a patient whose anatomy deviates from the template).
%                   Right lead: 0.9 mm between the lead surface and the nearest PLIC fibre.
%                   reco.native == reco.scrf (no brain-shift step); reco.mni is the native
%                   reconstruction warped back through the inverse transform, as Lead-DBS stores it.
%
% Changing anything here changes the self-test results: bump plan.phantomVersion in
% capsule_selftest_plan and regenerate tests/selftest_expected/phantom_v<N>.json.
%
% Requires Lead-DBS (ANTs binaries, ea_* helpers) and SPM12 (nifti / file_array) on the path.

subjId  = 'phantom';
if isfolder(rootDir), rmdir(rootDir, 's'); end
subjDir = fullfile(rootDir, 'derivatives', 'leaddbs', ['sub-', subjId]);
sp      = ea_space;                                     % .../templates/space/MNI152NLin2009bAsym/
base    = ['sub-', subjId];
for d = {'coregistration/anat', 'coregistration/log', 'normalization/log', ...
         'normalization/transformations', 'prefs', 'reconstruction', 'log'}
    mkdir(fullfile(subjDir, d{1}));
end
tmp = tempname; mkdir(tmp); cleanTmp = onCleanup(@() rmdir(tmp, 's'));

% Dataset root + raw-image record (one pre-op iso T1w, post-op CT, as typical Lead-DBS subjects)
writeText(fullfile(rootDir, 'dataset_description.json'), ...
    sprintf('{\n\t"Name": "CapsulePredictor self-test phantom",\n\t"BIDSVersion": "1.6.0",\n\t"DatasetType": "derivative"\n}\n'));
writeText(fullfile(subjDir, 'prefs', [base, '_desc-rawimages.json']), ...
    sprintf('{\n\t"preop": {"anat": {"iso_T1w": "%s_ses-preop_acq-iso_T1w"}},\n\t"postop": {"anat": {"CT": "%s_ses-postop_CT"}}\n}\n', base, base));
methodJson = sprintf('{\n\t"approval": 1,\n\t"method": "ANTs (Avants 2008)"\n}\n');
writeText(fullfile(subjDir, 'normalization', 'log', [base, '_desc-normmethod.json']), methodJson);
writeText(fullfile(subjDir, 'coregistration', 'log', [base, '_desc-coregmethod.json']), methodJson);

anchor = fullfile(subjDir, 'coregistration', 'anat', [base, '_ses-preop_space-anchorNative_desc-preproc_acq-iso_T1w.nii']);
lab    = {'GM', 'WM', 'CSF'};
trDir  = fullfile(subjDir, 'normalization', 'transformations');
fwdFile = fullfile(trDir, [base, '_from-anchorNative_to-MNI152NLin2009bAsym_desc-ants.nii.gz']);
invFile = fullfile(trDir, [base, '_from-MNI152NLin2009bAsym_to-anchorNative_desc-ants.nii.gz']);

map = phantomMap();
V   = spm_vol([sp, 't1.nii']);
mniGrid2 = coarseGrid(V.mat, V.dim, round(2 / abs(V.mat(1, 1))));   % 2 mm over the template box

% forward: on the MNI grid, absolute native coordinates phi(p)
writeDeformation(fullfile(tmp, 'y.nii'), mniGrid2, map.phi(gridMM(mniGrid2)));
ea_spm_fwd_displacement_field_to_ants(fullfile(tmp, 'y.nii'), fwdFile);
% inverse: on a native grid covering phi(template box), absolute MNI coordinates phi^-1(q)
[nat1, nat2] = nativeGrids(map, V);
writeDeformation(fullfile(tmp, 'iy.nii'), nat2, map.phiInv(gridMM(nat2)));
ea_spm_fwd_displacement_field_to_ants(fullfile(tmp, 'iy.nii'), invFile);

% template T1 + tissue masks resampled into native space (1 mm) with the file Lead-DBS uses for MNI -> native
ref = fullfile(tmp, 'nat1.nii');
nat1.fname = ref; nat1.dt = [2 0]; nat1.pinfo = [1; 0; 0]; nat1.descrip = 'phantom native grid';
spm_write_vol(nat1, zeros(nat1.dim, 'uint8'));
src = [{[sp, 't1.nii']}, arrayfun(@(k) sprintf('%sc%dmask.nii', sp, k), 1:3, 'UniformOutput', false)];
dst = [{anchor}, cellfun(@(l) strrep(anchor, '_T1w.nii', ['_mod-T1w_label-', l, '_mask.nii']), lab, 'UniformOutput', false)];
aat = ea_getExec(fullfile(ea_getearoot, 'ext_libs', 'ANTs', 'antsApplyTransforms'), escapePath = 1);
for k = 1:numel(src)
    cmd = sprintf('%s -d 3 -i %s -r %s -t %s -n Linear -u float -o %s', aat, ea_path_helper(src{k}), ...
        ea_path_helper(ref), ea_path_helper(invFile), ea_path_helper(dst{k}));
    [st, out] = system(cmd);
    assert(st == 0 && isfile(dst{k}), 'capsule_phantom_subject:ants', 'antsApplyTransforms failed: %s', out);
end

% Reconstruction: bilateral B33005 placed directly in native space (contact 1 = head, contact 8
% ring centre = tail, 6 mm apart; frontal-lateral entry), reconstructed rigidly there.
elmodel = 'Medtronic B33005';
o.elmodel = elmodel; o = ea_resolve_elspec(o);
headN = [15.76 -1.40 -16.53; -7.01 -3.39 -17.73];       % native mm; row 1 = right, 2 = left (Lead-DBS order)
tailN = [17.10  1.57 -11.49; -9.36 -0.75 -12.88];
toMNI = @(xyz) mapMM(xyz, anchor, [subjDir, filesep, 'inverseTransform']);
for i = 1:2
    [xu, yu] = ea_calcxy(headN(i, :), tailN(i, :));
    markers(i) = struct('head', headN(i, :), 'tail', tailN(i, :), ...
        'x', headN(i, :) + xu * o.elspec.lead_diameter / 2, ...
        'y', headN(i, :) + yu * o.elspec.lead_diameter / 2); %#ok<AGROW>
    reco.props(i).elmodel = elmodel;
    reco.props(i).manually_corrected = 1;
end
[coords, traj] = ea_resolvecoords(markers, elmodel);
for s = {'native', 'scrf'}
    reco.(s{1}).markers = markers; reco.(s{1}).coords_mm = coords; reco.(s{1}).trajectory = traj;
end
for i = 1:2
    mm = toMNI([markers(i).head; markers(i).tail; markers(i).x; markers(i).y]);
    mMNI(i) = struct('head', mm(1, :), 'tail', mm(2, :), 'x', mm(3, :), 'y', mm(4, :)); %#ok<AGROW>
    cMNI{i} = toMNI(coords{i}); tMNI{i} = toMNI(traj{i}); %#ok<AGROW>
end
reco.mni.markers = mMNI; reco.mni.coords_mm = cMNI; reco.mni.trajectory = tMNI;
save(fullfile(subjDir, 'reconstruction', [base, '_desc-reconstruction.mat']), 'reco');
end

% ---------------------------------------------------------------------------
function P = phantomMap()
ang = [4 -3 5] * pi / 180;                               % rotation about x, y, z
Rx = [1 0 0; 0 cos(ang(1)) -sin(ang(1)); 0 sin(ang(1)) cos(ang(1))];
Ry = [cos(ang(2)) 0 sin(ang(2)); 0 1 0; -sin(ang(2)) 0 cos(ang(2))];
Rz = [cos(ang(3)) -sin(ang(3)) 0; sin(ang(3)) cos(ang(3)) 0; 0 0 1];
A  = Rz * Ry * Rx * diag([1.04 0.97 1.02]);
c  = [0 -15 0];                                          % centre of the linear part (MNI mm)
t  = [4 12 -9];                                          % scanner offset (mm)
% broad bumps (basal ganglia scale) + tight bumps in the target region (electrode-capsule scale)
m  = [ 15 -10   0; -15 -10   0;   0  20  30; ...         % bump centres (MNI mm)
       15 -14  -7;  11 -17 -12];
a  = [2.0 -1.5 1.5; -1.5 1.0 2.0; 1.0 2.0 -1.0; ...       % bump amplitudes (mm)
      1.5 -1.0 1.0; -1.0 1.2 0.8];
s  = [25 25 25 5 4];                                     % bump widths (mm)
bump = @(p) gaussSum(p, m, a, s);
P.phi    = @(p) (p - c) * A' + c + t + bump(p);
P.phiInv = @(q) invertPhi(q, A, c, t, bump);
end

function d = gaussSum(p, m, a, s)
d = zeros(size(p));
for k = 1:size(m, 1)
    d = d + exp(-sum((p - m(k, :)).^2, 2) / (2 * s(k)^2)) * a(k, :);
end
end

function p = invertPhi(q, A, c, t, bump)
% fixed point p = A^-1 (q - c - t - bump(p)) + c; contraction factor ~0.3 (largest bump gradient)
Ai = inv(A)';
p  = (q - c - t) * Ai + c;
for it = 1:100
    pNew = (q - c - t - bump(p)) * Ai + c;
    if max(abs(pNew - p), [], 'all') < 1e-9, p = pNew; return, end
    p = pNew;
end
error('capsule_phantom_subject:inverse', 'Inverse deformation did not converge.');
end

function g = coarseGrid(mat, dim, step)
g.dim = ceil(dim / step);
g.mat = mat * [step 0 0 1-step; 0 step 0 1-step; 0 0 step 1-step; 0 0 0 1];   % coarse voxel 1 = fine voxel 1
end

function [g1, g2] = nativeGrids(P, V)
[i, j, k] = ndgrid([1 V.dim(1)], [1 V.dim(2)], [1 V.dim(3)]);
corners = [i(:) j(:) k(:) ones(8, 1)] * V.mat';
q  = P.phi(corners(:, 1:3));
lo = floor(min(q)) - 5; hi = ceil(max(q)) + 5;
g1.dim = hi - lo + 1;                                    % 1 mm, RAS axis-aligned
g1.mat = [eye(3), (lo - 1)'; 0 0 0 1];
g2 = coarseGrid(g1.mat, g1.dim, 2);                      % 2 mm for the inverse field
end

function xyz = gridMM(g)
[i, j, k] = ndgrid(1:g.dim(1), 1:g.dim(2), 1:g.dim(3));
xyz = [i(:) j(:) k(:) ones(numel(i), 1)] * g.mat';
xyz = xyz(:, 1:3);
end

function writeDeformation(fname, g, Y)
% SPM deformation convention: [X Y Z 1 3] float32, absolute mm coordinates
N = nifti;
N.dat = file_array(fname, [g.dim 1 3], 'float32-le', 0, 1, 0);
N.mat = g.mat; N.mat0 = g.mat; N.mat_intent = 'Aligned'; N.mat0_intent = 'Aligned';
N.descrip = 'Deformation';
create(N);
N.dat(:, :, :, 1, :) = reshape(single(Y), [g.dim 1 3]);
end

function out = mapMM(xyz, ref, stub)
aff = ea_get_affine(ref);
vx  = aff \ [xyz'; ones(1, size(xyz, 1))];
out = ea_map_coords(vx, ref, stub)';
out = out(:, 1:3);
end

function writeText(f, txt)
fid = fopen(f, 'w');
fprintf(fid, '%s', txt);
fclose(fid);
end
