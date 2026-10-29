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

function testLogfieldAggregationMatchesCapsPAM(tc)
% aggregate_logfield == CapsPAM route2 LOGFIELD (mean log1p), fixture of the StimFit-facing model.
fx = fixture(tc, 'logfield_postop');
for a = 1:numel(fx.amplitudes_mA)
    f = aggregate_logfield(fx.fiber_max_cstd, fx.amplitudes_mA(a), fx.reference_mA);
    tc.verifyEqual(f, fx.expected_logfield_cstd(a, :), 'AbsTol', 1e-9);
end
end

function testFastfieldBasisSuperposition(tc)
% Synthetic StimFit library in tempdir: a regular 6^3 grid (no warp) and one template per
% contact with a constant vector field (interpolation exact), fibres with nodes inside the
% box, one node outside the box (ignored) and one fibre entirely outside (peak 0). The
% engine must reproduce |sum_k (-pct_k/100) * template_k / simAmp| at every node, cache the
% basis, and serve the second call from the cache.
pat = fullfile(tc.TestData.tmp, 'sub-synthetic'); emodel = 'synthetic_emodel'; simAmp = 5; K = 4;
lib = fullfile(pat, 'StimFit', 'native', emodel); mkdir(lib);
[X, Y, Z] = ndgrid(0:5, 0:5, 0:5); grid_native = cat(4, X, Y, Z);                 % mm, 6x6x6x3
save(fullfile(pat, 'StimFit', 'native', 'grid_native_left.mat'), 'grid_native');
Ek = [100 0 0; 0 200 0; 0 0 300; 50 50 50];                                           % V/m per contact at 1 mA
for k = 1:K
    eg_4D = simAmp * cat(4, Ek(k, 1) * ones(6, 6, 6), Ek(k, 2) * ones(6, 6, 6), Ek(k, 3) * ones(6, 6, 6)); window = struct('Tdim', 6);
    save(fullfile(lib, sprintf('c%02d_a%02d_efield_left.mat', k, simAmp * 10)), 'eg_4D', 'window');
end
segs = cell(10, 1); rs = RandStream('twister', 'Seed', 3);
for s = 1:10
    n = 100 * 2; fibs = [0.5 + 4 * rand(rs, n, 3), reshape(repmat(1:100, 2, 1), [], 1)];  % two nodes per fibre, inside the box
    if s == 1, fibs(1:2, 1:3) = 50; end                                                   % fibre 1 of segment 1 entirely outside -> 0
    if s == 2, fibs(3, 1:3) = -20; end                                                    % one node of fibre 2 outside -> ignored
    segs{s} = fibs;
end
ctx = struct('side', 'left', 'sideTag', 'lh', 'numContacts', K, 'segs_native', {segs}, 'conductor', 'spm', ...
    'cacheDir', fullfile(pat, 'cache'), 'stimfit', struct('emodel', emodel, 'simAmp_mA', simAmp));
pct = [-33 -33 0 -34]; row = struct('Amplitude_mA', 2, 'c1', pct(1), 'c2', pct(2), 'c3', pct(3), 'c4', pct(4));
[fm, info] = fastfield_reference_fiber_max(row, pat, ctx);
expectedMag = norm((-pct / 100) * Ek);                                                 % constant everywhere inside the box
tc.verifyEqual(size(fm), [10 100]);
tc.verifyEqual(fm(1, 1), 0);                                                            % fibre outside the box
tc.verifyEqual(fm(1, 2:end), expectedMag * ones(1, 99), 'RelTol', 1e-6);
tc.verifyEqual(fm(2, :), expectedMag * ones(1, 100), 'RelTol', 1e-6);                   % one node outside is ignored
tc.verifyEqual(fm(3:10, :), expectedMag * ones(8, 100), 'RelTol', 1e-6);
tc.verifyFalse(info.cached); tc.verifyTrue(isfile(info.basisFile));
[fm2, info2] = fastfield_reference_fiber_max(row, pat, ctx);
tc.verifyTrue(info2.cached); tc.verifyEqual(fm2, fm);
feat = aggregate_logfield(fm, 2, 1); tc.verifyEqual(feat(3), mean(log1p(2 * expectedMag) * ones(1, 100)), 'RelTol', 1e-6);
% bipolar row: contact 1 cathodic, contact 2 anodic, IPG 0 -> E = E1 - E2
rowB = struct('Amplitude_mA', 1, 'c1', -100, 'c2', 100, 'c3', 0, 'c4', 0);
fmB = fastfield_reference_fiber_max(rowB, pat, ctx);
tc.verifyEqual(fmB(3, 1), norm(Ek(1, :) - Ek(2, :)), 'RelTol', 1e-6);
% missing library -> named error
ctxM = ctx; ctxM.stimfit.emodel = 'does_not_exist';
tc.verifyError(@() fastfield_reference_fiber_max(row, pat, ctxM), 'fastfield_reference_fiber_max:noLibrary');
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

function testFiberMaxUnitScaleAndCap(tc)
% A 1 mA Lead-DBS export holds V/mm; unitScale = 1000 gives V/m and the
% Lead-DBS one-sided clip at 1000 is re-applied after scaling.
sz = [8 8 8];
E = zeros([sz 3]);
E(2, 2, 2, :) = [0.3 0.4 0];      % 0.5 V/mm -> 500 V/m
E(5, 5, 5, :) = [0 0 1.5];        % 1.5 V/mm -> clipped to 1000 V/m
E(6, 6, 6, :) = [-1.5 0 0];       % negative side is not clipped -> 1500 V/m
f = fullfile(tc.TestData.tmp, 'synthetic_4D_vmm.nii');
niftiwrite(single(E), f);
aff = niftiinfo(f).Transform.T';
mm = @(ijk) subsref((aff * [ijk(:); 1])', struct('type', '()', 'subs', {{1:3}}));
seg = [mm([1 1 1]), 1; mm([4 4 4]), 2; mm([5 5 5]), 3];
fm = fiber_max_from_4d_nii(f, {seg}, 1000);
tc.verifyEqual(fm(1, 1:3), [500 1000 1500], 'AbsTol', 1e-3);
fm1 = fiber_max_from_4d_nii(f, {seg});                       % default scale 1: file units
tc.verifyEqual(fm1(1, 1:3), [0.5 1.5 1.5], 'AbsTol', 1e-6);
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

function testPamExtractionDroppedSegments(tc)
% Segments outside Lead-DBS's pre-filter sphere have no result files and no
% "Total axons" log line: 0 % (training convention). A segment OSS-DBS did
% simulate (log line present) but without files is still an error.
d = fullfile(tc.TestData.tmp, 'Results_dropped'); mkdir(d);
romans = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};
logTxt = '';
for k = 1:8
    for sidx = 1:9
        j = struct('percent_activated', 10 * k, 'percent_damaged', 0);
        fid = fopen(fullfile(d, sprintf('Pathway_status_Seg_%s_left_%d.json', romans{k}, sidx)), 'w');
        fwrite(fid, jsonencode(j)); fclose(fid);
    end
    logTxt = [logTxt, sprintf('INFO:ossdbs.point_analysis.pathway:Total axons in Seg_%s_left: 100\n', romans{k})]; %#ok<AGROW>
end
fid = fopen(fullfile(d, 'ossdbs.log'), 'w'); fwrite(fid, logTxt); fclose(fid);
[w, ~, per, dropped] = extract_plic_activations(d, 'lh');
tc.verifyEqual(w, [10 * (1:8), 0, 0], 'AbsTol', 1e-9);
tc.verifyEqual(dropped, [false(1, 8), true, true]);
tc.verifyTrue(all(per(:, 9:10) == 0, 'all'));
% simulated but incomplete -> error
fid = fopen(fullfile(d, 'ossdbs.log'), 'a'); fwrite(fid, sprintf('INFO:ossdbs.point_analysis.pathway:Total axons in Seg_IX_left: 100\n')); fclose(fid);
tc.verifyError(@() extract_plic_activations(d, 'lh'), 'extract_plic_activations:missing');
% no log at all: all-missing segments are still treated as dropped
delete(fullfile(d, 'ossdbs.log'));
[w2, ~, ~, dropped2] = extract_plic_activations(d, 'lh');
tc.verifyEqual(w2, [10 * (1:8), 0, 0], 'AbsTol', 1e-9);
tc.verifyEqual(dropped2, [false(1, 8), true, true]);
end

function testMergedExtractionMatchesTenFileConvention(tc)
% Merged run: Lead-DBS's filtered copy (data2.mat, left) maps renumbered ids to original
% ids; Axon_state carries renumbered ids + status. Per segment: activated / survived over
% the streamlines that survived the pre-filter; segments without survivors are 0 and dropped.
stimDir = fullfile(tc.TestData.tmp, 'merged_stim'); connName = 'PLIC_Sahin2026_merged_test';
resDir = fullfile(stimDir, 'OSS_sim_files_lh', 'Results'); mkdir(resDir); mkdir(fullfile(stimDir, connName));
% 3 segments x 4 streamlines (original ids 1..12); segment 3 is dropped by the pre-filter,
% segment 2 loses its first streamline (original id 5).
boundaries = struct('tract', {'I','II','III'}, 'nStreamlines', {4,4,4}, 'startIdx', {1,5,9}, 'endIdx', {4,8,12});
surv = [1 2 3 4 6 7 8];                      % original ids that survived, in order
fib = zeros(numel(surv) * 2, 5);
for i = 1:numel(surv), fib(2*i-1:2*i, :) = [i*[1 1]' i*[1 1]' i*[1 1]' [i; i] [surv(i); surv(i)]]; end
S.Combined_test_left = struct('fibers', fib, 'idx', 2 * ones(numel(surv), 1));
save(fullfile(stimDir, connName, 'data2.mat'), '-struct', 'S');
% status per renumbered id for each of 9 samples: seg I: ids 1-4 -> [1 1 -1 0]; seg II: ids 5-7 -> [1 0 0]
nDiam = 9;
for d = 1:nDiam
    st = [1 1 -1 0 1 0 0];
    if d == 9, st(4) = 1; end                 % last sample: one more activated in segment I
    fibers = zeros(numel(surv) * 2, 5);
    for i = 1:numel(surv), fibers(2*i-1:2*i, :) = [i i i i st(i); i i i i st(i)]; end
    save(fullfile(resDir, sprintf('Axon_state_Combined_test_left_%d.mat', d)), 'fibers');
end
[w, names, per, dropped] = extract_plic_activations_merged(stimDir, 'lh', connName, boundaries, nDiam);
tc.verifyEqual(names, {'Seg_I','Seg_II','Seg_III'});
tc.verifyEqual(dropped, [false false true]);
% seg I samples 1-8: 2 activated, 1 damaged of 4 -> 50 / (0.01*75) = 66.67; sample 9: 3 of 4, 1 damaged -> 100
tc.verifyEqual(per(1:8, 1), repmat(100 * 50 / 75, 8, 1), 'AbsTol', 1e-9);
tc.verifyEqual(per(9, 1), 100, 'AbsTol', 1e-9);
tc.verifyEqual(per(:, 2), repmat(100 / 3, nDiam, 1), 'AbsTol', 1e-9);   % 1 of 3 survivors, none damaged
tc.verifyTrue(all(per(:, 3) == 0));
tc.verifyEqual(w, apply_diameter_weighting(per, 2:10), 'AbsTol', 1e-12);
end
