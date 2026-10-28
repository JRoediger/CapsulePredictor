function tests = test_features
% TEST_FEATURES  Feature-engine aggregation tests against fixtures whose
% expectations were computed by CapsPAM's reference functions at export time
% (fixtures.feature_fixture in reference_data/models/*.mat). Data-free, no
% Lead-DBS or OSS-DBS needed.  Run:  runtests('tests/test_features.m')
tests = functiontests(localfunctions);
end

function setupOnce(tc)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(root, 'src'));
addpath(fullfile(root, 'src', 'helpers'));
addpath(fullfile(root, 'src', 'features'));
addpath(fullfile(root, 'reference_data'));
tc.TestData.modelsDir = fullfile(root, 'reference_data', 'models');
tc.TestData.tmp = tempname; mkdir(tc.TestData.tmp);
end

function teardownOnce(tc)
if isfolder(tc.TestData.tmp), rmdir(tc.TestData.tmp, 's'); end
end

function fx = fixture(tc, name)
m = load(fullfile(tc.TestData.modelsDir, [name '.mat']), 'fixtures');
fx = m.fixtures.feature_fixture;
end

function testFirminWeightingMatchesCapsPAM(tc)
% apply_diameter_weighting (CapsulePredictor) == ApplyDiamWeightPAM (CapsPAM).
fx = fixture(tc, 'pam');
w = apply_diameter_weighting(fx.perDiamPAM_cstd, fx.diameters_um);
tc.verifyEqual(w, fx.expected_wPAM_cstd, 'AbsTol', 1e-12);
tc.verifyEqual(sum(fx.firmin_weights), 1, 'AbsTol', 1e-12);
end

function testVtaAggregationMatchesCapsPAM(tc)
fx = fixture(tc, 'vta');
for a = 1:numel(fx.amplitudes_mA)
    f = aggregate_vta(fx.fiber_max_cstd, fx.amplitudes_mA(a), fx.reference_mA, fx.threshold_Vm);
    tc.verifyEqual(f, fx.expected_vta_cstd(a, :), 'AbsTol', 1e-12);
end
end

function testEfieldAggregationMatchesCapsPAM(tc)
fx = fixture(tc, 'efield');
for a = 1:numel(fx.amplitudes_mA)
    f = aggregate_efield(fx.fiber_max_cstd, fx.amplitudes_mA(a), fx.reference_mA);
    tc.verifyEqual(f, fx.expected_efield_cstd(a, :), 'AbsTol', 1e-9);
end
end

function testDistanceMatchesCapsPAM(tc)
fx = fixture(tc, 'distance');
f = segment_min_distance(fx.segs_cstd, fx.centroid);
tc.verifyEqual(f, fx.expected_dist_cstd, 'AbsTol', 1e-12);
end

function testFiberMaxFrom4DNii(tc)
% Synthetic 4D field: known voxel magnitudes, fibres placed at voxel centres,
% one fibre entirely outside the volume (-> 0), nearest-voxel sampling.
sz = [12 12 12];
E = zeros([sz 3]);
E(4, 5, 6, :) = [300 400 0];      % |E| = 500
E(7, 7, 7, :) = [0 0 1000];       % |E| = 1000
E(2, 2, 2, :) = [60 80 0];        % |E| = 100
f = fullfile(tc.TestData.tmp, 'synthetic_4D.nii');
niftiwrite(single(E), f);
info = niftiinfo(f);
aff = info.Transform.T';
mm = @(ijk) (aff * [ijk(:); 1])';                    % 0-based voxel -> mm
mm = @(ijk) subsref(mm(ijk), struct('type', '()', 'subs', {{1:3}}));
% Segment 1: fibre 1 passes voxels (3,4,5) and (6,6,6); fibre 2 passes (1,1,1) only;
% fibre 3 is outside; fibres 4..100 absent (no points at all).
seg1 = [mm([3 4 5]) + 0.2, 1; mm([6 6 6]) - 0.3, 1; mm([1 1 1]), 2; mm([40 40 40]), 3];
seg2 = [mm([1 1 1]) + 0.4, 1];
fm = fiber_max_from_4d_nii(f, {seg1, seg2});
tc.verifyEqual(size(fm), [2 100]);
tc.verifyEqual(fm(1, 1), 1000, 'AbsTol', 1e-6);
tc.verifyEqual(fm(1, 2), 100,  'AbsTol', 1e-6);
tc.verifyEqual(fm(1, 3), 0);
tc.verifyEqual(fm(2, 1), 100,  'AbsTol', 1e-6);
tc.verifyTrue(all(fm(:, 4:end) == 0, 'all'));
end

function testDistanceEngineRefusesMultiContact(tc)
ctx = struct('numContacts', 4, 'hasScrf', true, 'sideIdx', 1, 'side', 'right', ...
    'segs_native', {repmat({[0 0 0 1]}, 1, 10)});
ctx.reco.scrf.coords_mm = {[1 0 0; 2 0 0; 3 0 0; 4 0 0], []};
row = struct('Hemisphere', 'right', 'Amplitude_mA', 2, 'IPG', 100, 'c1', -50, 'c2', -50, 'c3', 0, 'c4', 0);
tc.verifyWarning(@() compute_feature_distance(row, '', ctx), 'compute_feature_distance:multiContact');
f = compute_feature_distance(row, '', ctx);
tc.verifyTrue(all(isnan(f)));
rowA = struct('Hemisphere', 'right', 'Amplitude_mA', 2, 'IPG', -100, 'c1', 100, 'c2', 0, 'c3', 0, 'c4', 0);
tc.verifyWarning(@() compute_feature_distance(rowA, '', ctx), 'compute_feature_distance:anodicContact');
rowOK = struct('Hemisphere', 'right', 'Amplitude_mA', 2, 'IPG', 100, 'c1', 0, 'c2', -100, 'c3', 0, 'c4', 0);
[f, info] = compute_feature_distance(rowOK, '', ctx);
tc.verifyEqual(f, 2 * ones(1, 10), 'AbsTol', 1e-12);   % contact 2 at (2,0,0), segments at origin
tc.verifyEqual(info.contact, 2);
end

function testNaturalOrderOfPamExtraction(tc)
% extract_plic_activations reads Seg_<roman>_<side> JSONs into natural order.
d = fullfile(tc.TestData.tmp, 'Results'); mkdir(d);
romans = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};
for k = 1:10
    for sidx = 1:9
        j = struct('percent_activated', 10 * k, 'percent_damaged', 0);
        fid = fopen(fullfile(d, sprintf('Pathway_status_Seg_%s_right_%d.json', romans{k}, sidx)), 'w');
        fwrite(fid, jsonencode(j)); fclose(fid);
    end
end
w = extract_plic_activations(d, 'rh');
tc.verifyEqual(w, 10 * (1:10), 'AbsTol', 1e-9);        % Seg_I -> 10, ..., Seg_X -> 100
end
