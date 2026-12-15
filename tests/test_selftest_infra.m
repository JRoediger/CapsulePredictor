function tests = test_selftest_infra
% TEST_SELFTEST_INFRA  Self-test machinery: plan, grading, progress estimate, state files, and (when
% Lead-DBS + SPM are on the path) the phantom generator.  Run:  runtests('tests/test_selftest_infra.m')
tests = functiontests(localfunctions);
end

function setupOnce(tc)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(root);
addpath(fullfile(root, 'src', 'selftest'));
addpath(fullfile(root, 'src', 'features'));     % warp_plic_segments_to_native (phantom test)
tc.TestData.root = root;
tc.TestData.tmp = tempname; mkdir(tc.TestData.tmp);
end

function teardownOnce(tc)
if isfolder(tc.TestData.tmp), rmdir(tc.TestData.tmp, 's'); end
end

%% plan -----------------------------------------------------------------------------------------
function testPlanRows(tc)
plan = capsule_selftest_plan();
fs = {plan.rows.featureset};
tc.verifyEqual(sum(strcmp(fs, 'pam')), 1, 'exactly one PAM row (each costs a full OSS-DBS + NEURON run)');
tc.verifyEqual([plan.rows(strcmp(fs, 'pam')).amplitude], 4);
for k = {'distance', 'efield', 'vta'}
    tc.verifyEqual([plan.rows(strcmp(fs, k{1})).amplitude], [1 2 3 4 5], k{1});
end
tc.verifyEqual(fs{end}, 'pam', 'the long PAM row runs last so cheap failures surface first');
tc.verifyEqual(plan.expectedFile, sprintf('phantom_v%d.json', plan.phantomVersion));
tc.verifyEqual([plan.tol.prob_pass, plan.tol.prob_fail], [0.01 0.05]);
end

function testPlanExpectedDuration(tc)
% The GUI promises "about 10 minutes": keep the plan's own estimate in that range.
plan = capsule_selftest_plan();
s = plan.seconds.startup + plan.seconds.checks + plan.seconds.phantom;
seen = {};
for r = plan.rows
    if any(strcmp(seen, r.featureset)), s = s + plan.seconds.row.(r.featureset);
    else, s = s + plan.seconds.firstRow.(r.featureset); seen{end+1} = r.featureset; end %#ok<AGROW>
end
tc.verifyGreaterThan(s / 60, 6);
tc.verifyLessThan(s / 60, 10);
end

%% grading --------------------------------------------------------------------------------------
function testClassifyThreeLevel(tc)
tol = struct('prob_pass', 0.01, 'prob_fail', 0.05, 'feat_abs', 20);
tc.verifyEqual(capsule_selftest_classify(0.000, 0, tol), 'pass');
tc.verifyEqual(capsule_selftest_classify(0.010, 0, tol), 'pass');
tc.verifyEqual(capsule_selftest_classify(0.011, 0, tol), 'warn');
tc.verifyEqual(capsule_selftest_classify(0.050, 0, tol), 'warn');
tc.verifyEqual(capsule_selftest_classify(0.051, 0, tol), 'fail');
tc.verifyEqual(capsule_selftest_classify(0.000, 21, tol), 'fail', 'feature deviation fails the row');
tc.verifyEqual(capsule_selftest_classify(NaN, 0, tol), 'fail');
[~, lbl] = capsule_selftest_classify(0.02, 0, tol);
tc.verifyEqual(lbl, 'imperfect fit');
end

function testDeviationIncludesCI(tc)
% A changed confidence interval is graded like a changed probability.
e = struct('prob', 0.50, 'ci_low', 0.40, 'ci_up', 0.60, 'feat', zeros(1, 10));
r = e;
[dev, dp, dci, df] = capsule_selftest_deviation(r, e);
tc.verifyEqual([dev dp dci df], [0 0 0 0]);
r.ci_up = 0.63;                                   % probability unchanged, upper bound off by 0.03
[dev, dp, dci] = capsule_selftest_deviation(r, e);
tc.verifyEqual(dp, 0); tc.verifyEqual(dci, 0.03, 'AbsTol', 1e-12); tc.verifyEqual(dev, 0.03, 'AbsTol', 1e-12);
tol = struct('prob_pass', 0.01, 'prob_fail', 0.05, 'feat_abs', 20);
tc.verifyEqual(capsule_selftest_classify(dev, 0, tol), 'warn');
r.ci_low = NaN;                                   % a missing bound fails the row
tc.verifyTrue(isnan(capsule_selftest_deviation(r, e)));
tc.verifyEqual(capsule_selftest_classify(capsule_selftest_deviation(r, e), 0, tol), 'fail');
end

%% progress -------------------------------------------------------------------------------------
function testProgressAtStart(tc)
s.steps = steps({'start MATLAB', 45, 'running', 0}, {'checks', 8, 'pending'}, {'pam 3.00 mA', 345, 'pending'});
p = capsule_selftest_progress(s, 10);
tc.verifyEqual(p.current, 'start MATLAB');
tc.verifyEqual(p.secondsLeft, (45 - 10) + 8 + 345, 'AbsTol', 1e-9);
tc.verifyEqual(p.percent, 100 * 10 / 398, 'AbsTol', 1e-9);
end

function testProgressRescalesBySpeed(tc)
% the heavy finished step took twice as long as expected -> the rest is estimated twice as long
s.steps = steps({'start MATLAB', 40, 'pass', [], 5}, {'checks', 10, 'pass', [], 3}, ...
                {'efield 1.00 mA', 60, 'pass', [], 120}, {'pam 3.00 mA', 300, 'running', 1000});
p = capsule_selftest_progress(s, 1030);
tc.verifyEqual(p.secondsLeft, 600 - 30, 'AbsTol', 1e-9);
tc.verifyEqual(p.percent, 100 * (110 + (30 / 600) * 300) / 410, 'AbsTol', 1e-9);
tc.verifyTrue(contains(p.text, 'pam 3.00 mA'));
end

function testProgressIgnoresStartupSpeed(tc)
% a fast MATLAB start (5 s instead of 40 s) must not shrink the estimate for the simulations
s.steps = steps({'start MATLAB', 40, 'pass', [], 5}, {'build phantom', 30, 'pass', [], 30}, ...
                {'pam 3.00 mA', 300, 'running', 0});
p = capsule_selftest_progress(s, 100);
tc.verifyEqual(p.secondsLeft, 200, 'AbsTol', 1e-9);
end

function testProgressOverdueSaysAlmostDone(tc)
s.steps = steps({'build phantom', 30, 'pass', [], 30}, {'pam 3.00 mA', 300, 'running', 0});
p = capsule_selftest_progress(s, 400);
tc.verifyTrue(contains(p.text, 'almost done'));
end

function testProgressOverdueStepNeverReaches100(tc)
s.steps = steps({'checks', 10, 'pass', [], 10}, {'pam 3.00 mA', 300, 'running', 0});
p = capsule_selftest_progress(s, 5000);
tc.verifyLessThan(p.percent, 100);
tc.verifyGreaterThan(p.secondsLeft, 0);
end

function testProgressDone(tc)
s.steps = steps({'checks', 10, 'pass', [], 10}, {'pam 3.00 mA', 300, 'warn', [], 310});
p = capsule_selftest_progress(s, 0);
tc.verifyEqual(p.percent, 100);
tc.verifyEqual(p.secondsLeft, 0);
end

%% state files ----------------------------------------------------------------------------------
function testJsonRoundTripAtomic(tc)
f = fullfile(tc.TestData.tmp, 'sub', 'status.json');
s = struct('state', 'running', 'steps', struct('name', {'a', 'b'}, 'expected_s', {1, 2}));
capsule_selftest_json('write', f, s);
r = capsule_selftest_json('read', f);
tc.verifyEqual(r.state, 'running');
tc.verifyEqual({r.steps.name}, {'a', 'b'});
tc.verifyEmpty(dir([f, '.tmp*']), 'no temporary file left behind');
tc.verifyEmpty(capsule_selftest_json('read', fullfile(tc.TestData.tmp, 'missing.json')));
end

%% phantom generator (needs Lead-DBS + SPM12 on the path, ~30 s) ----------------------------------
function testPhantomGenerator(tc)
tc.assumeTrue(exist('ea_getearoot', 'file') == 2 && exist('spm_vol', 'file') == 2, ...
    'Lead-DBS and SPM12 not on the path: phantom generator not tested.');
[sd, map] = capsule_phantom_subject(fullfile(tc.TestData.tmp, 'phantom'));
tc.verifyTrue(isfolder(sd));
% folding-free and locally non-linear around the target (MNI 15, -14, -7)
[x, y, z] = ndgrid(5:1:25, -24:1:-4, -18:1:2); P = [x(:) y(:) z(:)]; Q = map.phi(P);
X = [P ones(size(P, 1), 1)];
tc.verifyGreaterThan(max(vecnorm(Q - X * (X \ Q), 2, 2)), 1, 'non-linear part around the target (mm)');
% Lead-DBS reads it as a normal subject
opts = ea_getptopts(sd);
tc.verifyEqual(opts.elmodel, 'Medtronic B33005');
% the transform files Lead-DBS uses reproduce the analytic deformation
pts = [12 -13.5 -8; 15 -10 0; -20 5 30; 0 -30 -15];
sp = ea_space; ref = [sp 't2.nii']; aff = ea_get_affine(ref);
nat = ea_map_coords(aff \ [pts'; ones(1, 4)], ref, [sd filesep 'forwardTransform'])';
% the 2 mm warp grid smooths the tight 4-5 mm target-region bumps by up to ~0.13 mm
tc.verifyLessThan(max(vecnorm(nat(:, 1:3) - map.phi(pts), 2, 2)), 0.2, 'forward file vs analytic map (mm)');
anchor = dir(fullfile(sd, 'coregistration', 'anat', '*_acq-iso_T1w.nii'));
anchor = fullfile(anchor.folder, anchor.name);
back = ea_map_coords(ea_get_affine(anchor) \ [nat(:, 1:3)'; ones(1, 4)], anchor, [sd filesep 'inverseTransform'])';
tc.verifyLessThan(max(vecnorm(back(:, 1:3) - pts, 2, 2)), 0.1, 'round trip MNI -> native -> MNI (mm)');
tc.verifyGreaterThan(max(vecnorm(nat(:, 1:3) - pts, 2, 2)), 5, 'the deformation is not trivial');
% electrodes: placed directly in native space; the MNI copy is the native lead warped back
r = load(fullfile(sd, 'reconstruction', 'sub-phantom_desc-reconstruction.mat'));
tc.verifyEqual(r.reco.native.markers(1).head, [15.76 -1.40 -16.53], 'AbsTol', 1e-9);
tc.verifyEqual(r.reco.native.coords_mm, r.reco.scrf.coords_mm);
tc.verifyEqual(r.reco.mni.markers(1).head, map.phiInv(r.reco.native.markers(1).head), 'AbsTol', 0.2);
% no PLIC fibre inside the right lead (radius 0.635 mm), so OSS-DBS does not drop damaged fibres
segs = warp_plic_segments_to_native(sd, 'right');
F = double(cell2mat(cellfun(@(x) x(:, 1:3), segs(:), 'UniformOutput', false)));
h = r.reco.native.markers(1).head; tl = r.reco.native.markers(1).tail; ab = tl - h;
tt = max(-2 / 6, min(1 + 10 / 6, ((F - h) * ab') / (ab * ab')));
tc.verifyGreaterThan(min(vecnorm(F - (h + tt * ab), 2, 2)) - 0.635, 0.5, 'gap lead surface - nearest fibre (mm)');
end

%% helpers --------------------------------------------------------------------------------------
function s = steps(varargin)
s = struct('name', {}, 'expected_s', {}, 'status', {}, 'started', {}, 'seconds', {});
for i = 1:numel(varargin)
    a = [varargin{i}, cell(1, 5 - numel(varargin{i}))];
    s(end+1) = struct('name', a{1}, 'expected_s', a{2}, 'status', a{3}, 'started', a{4}, 'seconds', a{5}); %#ok<AGROW>
end
end
