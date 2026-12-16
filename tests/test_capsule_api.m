function tests = test_capsule_api
% TEST_CAPSULE_API  The StimFit-facing API (capsule_models, capsule_load, capsule_prob) and its shared
% core with the GUI engine (fastfield_basis, fastfield_superpose), on synthetic StimFit libraries in
% tempdir. Data-free, no Lead-DBS or OSS-DBS needed (the PLIC warp is served from a synthetic cache).
%
% The synthetic per-contact fields are affine in space, so linear interpolation on the grid is exact
% and every probability can be checked against a direct per-node evaluation. Contact 3 is NaN on
% part of the grid (its interpolant covers x >= 2 only), some fibre nodes lie outside the grid, one
% fibre lies entirely outside: the reference applies the original engine's rules (a node counts
% only where every contact with a non-zero weight is finite; a fibre without such a node has peak 0).
%   Run:  runtests('tests/test_capsule_api.m')
tests = functiontests(localfunctions);
end

function setupOnce(tc)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(root, 'src'));
addpath(fullfile(root, 'src', 'helpers'));
addpath(fullfile(root, 'src', 'features'));
addpath(fullfile(root, 'src', 'env'));
tc.TestData.modelsDir = fullfile(root, 'reference_data', 'models');
tc.TestData.tmp = tempname; mkdir(tc.TestData.tmp);
rs = RandStream('twister', 'Seed', 11);
K = 8;
tc.TestData.a = 40 + 80 * rand(rs, K, 3);                 % V/m at 1 mA
tc.TestData.G = 30 * randn(rs, 3, 3, K);                  % V/m per mm at 1 mA
segs = cell(1, 10);
for s = 1:10
    fibs = [0.5 + 4 * rand(rs, 300, 3), reshape(repmat(1:100, 3, 1), [], 1)];   % three nodes per fibre
    if s == 1, fibs(1:3, 1:3) = 50; end                                         % fibre 1 entirely outside
    if s == 2, fibs(4, 1:3) = -20; end                                          % one node of fibre 2 outside
    segs{s} = single(fibs);
end
tc.TestData.segs = segs;
end

function teardownOnce(tc)
if isfolder(tc.TestData.tmp), rmdir(tc.TestData.tmp, 's'); end
end

%% ---- tests ------------------------------------------------------------------------------------

function testModelsList(tc)
T = capsule_models();
tc.verifyEqual(sort({T.key}), sort({'vta_postop', 'efield_postop', 'logfield_postop'}));
tc.verifyEqual({T([T.default]).key}, {'efield_postop'});
end

function testProbMatchesDirectEvaluation(tc)
pat = make_patient(tc, 'direct', 8, 'legacy', 1);
C = settings8();
for key = {'vta_postop', 'efield_postop', 'logfield_postop'}
    M = capsule_load(key{1}, pat, 'left');
    p = capsule_prob(M, C);
    tc.verifyEqual(size(p), [1 size(C, 2)]);
    tc.verifyEqual(p, reference_prob(tc, C, key{1}, 1), 'AbsTol', 1e-9, key{1});
end
end

function testMatrixEqualsColumns(tc)
pat = make_patient(tc, 'columns', 8, 'legacy', 1);
M = capsule_load('logfield_postop', pat, 'left');
C = settings8();
pc = arrayfun(@(j) capsule_prob(M, C(:, j)), 1:size(C, 2));
tc.verifyEqual(capsule_prob(M, C), pc, 'AbsTol', 1e-12);
tc.verifyEqual(capsule_prob(M, C(:, 2)'), pc(2));                      % a row vector is one setting
end

function testApiEqualsGuiEngine(tc)
% The GUI's row (c1 = -25 %, c2 = -75 %, 2 mA) and the API's currents (0.5, 1.5 mA) give the same
% weights exactly, so the same basis file, features and probability, bit for bit.
pat = make_patient(tc, 'gui', 8, 'legacy', 1);
M = capsule_load('logfield_postop', pat, 'left');
ctx = struct('side', 'left', 'sideTag', 'lh', 'numContacts', 8, 'segs_native', {tc.TestData.segs}, ...
    'conductor', 'spm', 'cacheDir', fullfile(pat, 'stimulations', 'predictions', 'MotorContractions_Roediger2026', 'capsule_cache'));
row = struct('Amplitude_mA', 2, 'c1', -25, 'c2', -75, 'c3', 0, 'c4', 0, 'c5', 0, 'c6', 0, 'c7', 0, 'c8', 0);
[feat, info] = compute_feature_fastfield(row, 'label', pat, ctx, 'logfield');
tc.verifyTrue(info.cached);                                             % capsule_load built it
tc.verifyEqual(info.basisFile, M.basisFile);
pGui = predict_capsule(feat, 2, M.model);
tc.verifyTrue(isequal(capsule_prob(M, [0.5; 1.5; 0; 0; 0; 0; 0; 0]), pGui));
end

function testZeroCurrent(tc)
pat = make_patient(tc, 'zero', 8, 'legacy', 1);
M = capsule_load('efield_postop', pat, 'left');
tc.verifyEqual(capsule_prob(M, zeros(8, 1)), predict_capsule(zeros(1, 10), 0, M.model));
end

function testRefactoredLayoutFirst(tc)
pat = make_patient(tc, 'layouts', 8, 'legacy', 1);
make_patient(tc, 'layouts', 8, 'refactored', 2, 'model_a');            % same patient, fields x2
M = capsule_load('efield_postop', pat, 'left');
tc.verifyEqual(M.library.layout, 'refactored');
C = settings8();
tc.verifyEqual(capsule_prob(M, C), reference_prob(tc, C, 'efield_postop', 2), 'AbsTol', 1e-9);
make_patient(tc, 'layouts', 8, 'refactored', 2, 'model_b');
tc.verifyError(@() capsule_load('efield_postop', pat, 'left'), 'stimfit_library_paths:ambiguous');
end

function testGivenLibraryCacheFileAndInvalidation(tc)
pat = make_patient(tc, 'given', 8, 'legacy', 1);
lib = stimfit_library_paths(pat, 'left', 'spm', []);
lib = struct('gridFile', lib.gridFile, 'templateFiles', {lib.templateFiles}, 'simAmp_mA', 5);
cf = fullfile(tc.TestData.tmp, 'given_basis', 'fastfield_basis_left.mat');
M1 = capsule_load('logfield_postop', pat, 'left', lib, 'CacheFile', cf);
tc.verifyEqual(M1.basisFile, cf); tc.verifyTrue(isfile(cf));
d1 = dir(cf);
M2 = capsule_load('logfield_postop', pat, 'left', lib, 'CacheFile', cf);
tc.verifyEqual(M2.basisKey, M1.basisKey); d2 = dir(cf); tc.verifyEqual(d2.datenum, d1.datenum);   % served from the cache
% a regenerated template (other values, other file) invalidates the basis
t = load(lib.templateFiles{1}); t.eg_4D = 2 * t.eg_4D; t.regenerated = true; save(lib.templateFiles{1}, '-struct', 't');
M3 = capsule_load('logfield_postop', pat, 'left', lib, 'CacheFile', cf);
tc.verifyNotEqual(M3.basisKey, M1.basisKey);
tc.verifyNotEqual(capsule_prob(M3, [2; 0; 0; 0; 0; 0; 0; 0]), capsule_prob(M1, [2; 0; 0; 0; 0; 0; 0; 0]));
% so do moved fibre nodes (a redone normalisation keeps their count)
f = fullfile(pat, 'miscellaneous', 'invnorm_sahin_cst', 'lh', 'CSTd_10.mat');
c = load(f); c.fibers(5, 1) = c.fibers(5, 1) + 0.1; save(f, '-struct', 'c');
M4 = capsule_load('logfield_postop', pat, 'left', lib, 'CacheFile', cf);
tc.verifyNotEqual(M4.basisKey, M3.basisKey);
end

function testPruningIsExact(tc)
% The kept nodes are those inside the grid's box and finite for some contact; the superposition on
% them equals the per-fibre loop of the original engine over ALL nodes.
pat = make_patient(tc, 'prune', 8, 'legacy', 1);
L = stimfit_library_paths(pat, 'left', 'spm', []);
B = fastfield_basis(L, tc.TestData.segs);
tc.verifyLessThan(B.nNode, B.nNodeAll);
tc.verifyNotEmpty(B.partialRows);                                      % contact 3 is partly NaN
W = settings8() ./ max(sum(max(settings8(), 0), 1), eps);
fm = fastfield_superpose(B, W);
tc.verifyEqual(fm, reference_peaks(tc, W, 1), 'RelTol', 1e-6);         % the basis is stored in single precision
end

function testErrors(tc)
pat = make_patient(tc, 'errors', 8, 'legacy', 1);
tc.verifyError(@() capsule_load('efield', pat, 'left'), 'capsule_load:unknownModel');   % published model: not for StimFit
tc.verifyError(@() capsule_load('logfield_postop', pat, 'right'), 'capsule_load:noLibrary');
M = capsule_load('logfield_postop', pat, 'left');
tc.verifyError(@() capsule_prob(M, ones(4, 1)), 'capsule_prob:size');
end

function testLibraryCheckAgainstReconstruction(tc)
% Without a reconstruction only the side stamps are checked (the synthetic libraries here carry
% none); with one whose contacts are far from the templates' field maxima, the library is refused.
pat = make_patient(tc, 'recocheck', 8, 'legacy', 1);
M = capsule_load('logfield_postop', pat, 'left');
tc.verifyTrue(M.libraryCheck.ok);
tc.verifyEqual(M.libraryCheck.coords, '');
mkdir(fullfile(pat, 'reconstruction'));
reco.scrf.coords_mm = {[], 100 + [zeros(8, 2), (1:8)' * 1.5]};      % left lead 100 mm away from the grid
save(fullfile(pat, 'reconstruction', 'sub-x_desc-reconstruction.mat'), 'reco');
tc.verifyError(@() capsule_load('logfield_postop', pat, 'left'), 'capsule_load:libraryMismatch');
end

function testLeadTypeWarning(tc)
pat = make_patient(tc, 'k4', 4, 'legacy', 1);
tc.verifyWarning(@() capsule_load('logfield_postop', pat, 'left'), 'capsule_load:leadType');
end

function testPlainData(tc)
pat = make_patient(tc, 'plain', 8, 'legacy', 1);
M = capsule_load('logfield_postop', pat, 'left');
tc.verifyEmpty(non_plain(M, 'M'));
end

%% ---- synthetic data and references ------------------------------------------------------------

function C = settings8()
% mA per contact (columns): monopolar, fractionated, three-way, bipolar (contact 3 anodic), zero
C = zeros(8, 6);
C(1, 1) = 2; C([1 2], 2) = [0.5; 1.5]; C([2 3 4], 3) = [1; 1; 1]; C([2 5], 4) = [1.5; 1.5];
C([1 3], 5) = [2; -1];
end

function pat = make_patient(tc, name, K, layout, scale, modelId)
% A patient folder with a StimFit library (legacy or refactored layout, fields x scale) and a
% synthetic PLIC warp cache. Contact 3's template is NaN for x < 2 (grid planes x = 0 and 1).
pat = fullfile(tc.TestData.tmp, ['sub-' name]);
[X, Y, Z] = ndgrid(0:5, 0:5, 0:5); grid_native = cat(4, X, Y, Z);
switch layout
    case 'legacy',     space = fullfile(pat, 'StimFit', 'native');
    case 'refactored', space = fullfile(pat, 'StimFit', 'cache', modelId, 'native');
end
lib = fullfile(space, 'elmov_mA_Heterogeneous_ColeCole4'); if ~isfolder(lib), mkdir(lib); end
save(fullfile(space, 'grid_native_left.mat'), 'grid_native');
P = reshape(grid_native, [], 3);
for k = 1:K
    Ek = scale * field_at(tc, k, P);
    if k == 3, Ek(P(:, 1) < 2, :) = NaN; end
    eg_4D = 5 * reshape(Ek, 6, 6, 6, 3); window = struct('Tdim', 6); %#ok<NASGU>
    save(fullfile(lib, sprintf('c%02d_a50_efield_left.mat', k)), 'eg_4D', 'window');
end
cst = fullfile(pat, 'miscellaneous', 'invnorm_sahin_cst', 'lh'); if ~isfolder(cst), mkdir(cst); end
for k = 1:10
    fibers = tc.TestData.segs{k}; save(fullfile(cst, sprintf('CSTd_%d.mat', 11 - k)), 'fibers');
end
end

function E = field_at(tc, k, P)
E = tc.TestData.a(k, :) + P * tc.TestData.G(:, :, k)';
end

function fm = reference_peaks(tc, W, scale)
% The original engine's per-fibre loop over all nodes, on the analytic fields.
n = size(W, 2); fm = zeros(10, 100, n);
for s = 1:10
    f = double(tc.TestData.segs{s});
    for fib = 1:100
        P = f(f(:, 4) == fib, 1:3);
        inBox = all(P >= 0 & P <= 5, 2);
        for j = 1:n
            E = zeros(size(P, 1), 3); ok = inBox;
            for k = find(W(:, j) ~= 0)'
                E = E + W(k, j) * scale * field_at(tc, k, P);
                if k == 3, ok = ok & P(:, 1) >= 2; end
            end
            mag = sqrt(sum(E .^ 2, 2));
            if any(ok), fm(s, fib, j) = max(mag(ok)); end
        end
    end
end
end

function p = reference_prob(tc, C, key, scale)
m = load(fullfile(tc.TestData.modelsDir, [key '.mat']));
fam = regexprep(key, '_postop$', '');
A = sum(max(C, 0), 1); W = C ./ A; W(:, A == 0) = 0;
fm = reference_peaks(tc, W, scale);
p = arrayfun(@(j) predict_capsule(aggregate_feature(fm(:, :, j), A(j), 1, fam), A(j), m), 1:size(C, 2));
end

function bad = non_plain(x, where)
% Paths of fields that are not plain data (handles, objects, ...).
bad = {};
if isstruct(x)
    for i = 1:numel(x)
        for f = fieldnames(x)'
            bad = [bad, non_plain(x(i).(f{1}), [where '.' f{1}])]; %#ok<AGROW>
        end
    end
elseif iscell(x)
    for i = 1:numel(x), bad = [bad, non_plain(x{i}, sprintf('%s{%d}', where, i))]; end %#ok<AGROW>
elseif ~(isnumeric(x) || islogical(x) || ischar(x) || isstring(x))
    bad = {[where ' (' class(x) ')']};
end
end
