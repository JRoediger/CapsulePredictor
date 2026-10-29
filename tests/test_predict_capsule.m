function tests = test_predict_capsule
% TEST_PREDICT_CAPSULE  Apply-layer tests against the golden rows exported by
% CapsPAM (scripts/export_models_for_capsulepredictor.m). Data-free, no
% Lead-DBS needed.  Run:  runtests('tests/test_predict_capsule.m')
tests = functiontests(localfunctions);
end

function setupOnce(tc)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(root, 'src'));
tc.TestData.modelsDir = fullfile(root, 'reference_data', 'models');
addpath(fullfile(root, 'src', 'helpers'), fullfile(root, 'src', 'features'));
tc.TestData.sets = {stimtable_featuresets().key};        % every registry model, published and StimFit-facing
tc.TestData.tolBit = 1e-10;   % same as the self-test's apply-layer check and the eta/se checks below; 1e-12 failed on Linux by 1.05e-12 (pam row 3 ci_up, R2024b)
end

function m = loadModel(tc, name)
f = fullfile(tc.TestData.modelsDir, [name '.mat']);
assert(isfile(f), 'model file missing: %s', f);
m = load(f);
end

function testSchema(tc)
req = {'feature_set', 'glme_coef', 'glme_coef_names', 'glme_cov', 're_cov', 're_cov_names', ...
       'marginalizeRE', 'marginalize_method', 'pca_coeff', 'pca_mu', 'feature_recipe', 'metadata', 'golden', 'fixtures'};
for s = tc.TestData.sets
    m = loadModel(tc, s{1});
    for r = req, tc.verifyTrue(isfield(m, r{1}), sprintf('%s: missing %s', s{1}, r{1})); end
    fsr = stimtable_featuresets(s{1});
    tc.verifyEqual(char(m.feature_set), fsr.family, sprintf('%s: feature_set must be the family', s{1}));
    if ~fsr.published, tc.verifyEqual(char(m.model_name), s{1}, sprintf('%s: model_name must be the registry key', s{1})); end
    tc.verifyEqual(size(m.pca_coeff), [10 4]);
    tc.verifyEqual(numel(m.pca_mu), 10);
    tc.verifyEqual(numel(m.glme_coef), numel(m.glme_coef_names));
    tc.verifyEqual(size(m.glme_cov), numel(m.glme_coef) * [1 1]);
    if strcmp(fsr.cohort, 'postop')        % (1|hemID): intercept-only block, no cond term
        tc.verifyEqual(size(m.re_cov), [1 1]);
        tc.verifyFalse(any(contains(m.glme_coef_names, 'cond')));
    else                                   % (cond|hemID): the paper's pooled models
        tc.verifyEqual(size(m.re_cov), [2 2]);
    end
    tc.verifyTrue(logical(m.marginalizeRE));
    tc.verifyEqual(m.feature_recipe.cond_pinned, 1);
    tc.verifyTrue(any(strcmp(m.metadata.ci_quantile, {'t', 'z'})));
    tc.verifyTrue(isstruct(m.golden) && numel(m.golden) >= 1);
    for f = {'feat', 'amplitude', 'prob', 'ci_low', 'ci_up'}
        tc.verifyTrue(isfield(m.golden, f{1}), sprintf('%s: golden lacks %s', s{1}, f{1}));
    end
    tc.verifyEqual(size(m.golden(1).feat), [1 10]);
end
end

function testGoldenRows(tc)
% Probability and CI reproduce CapsPAM's reference path on every golden row.
for s = tc.TestData.sets
    m = loadModel(tc, s{1}); g = m.golden;
    nExact = 0;
    for r = 1:numel(g)
        [p, lo, up, info] = predict_capsule(g(r).feat, g(r).amplitude, m);
        tc.verifyEqual(p,  g(r).prob,   'AbsTol', tc.TestData.tolBit, sprintf('%s row %d prob', s{1}, r));
        tc.verifyEqual(lo, g(r).ci_low, 'AbsTol', tc.TestData.tolBit, sprintf('%s row %d ci_low', s{1}, r));
        tc.verifyEqual(up, g(r).ci_up,  'AbsTol', tc.TestData.tolBit, sprintf('%s row %d ci_up', s{1}, r));
        tc.verifyEqual(info.eta, g(r).eta, 'AbsTol', 1e-10);
        tc.verifyEqual(info.se,  g(r).se,  'AbsTol', 1e-10);
        nExact = nExact + (p == g(r).prob);
    end
    fprintf('  %-9s %d/%d golden probabilities bit-identical\n', s{1}, nExact, numel(g));
end
end

function testCIConventionMatchesPredict(tc)
% The marginalised bounds equal the marginalised predict() bounds stored at export.
for s = tc.TestData.sets
    m = loadModel(tc, s{1}); g = m.golden;
    for r = 1:numel(g)
        [~, lo, up] = predict_capsule(g(r).feat, g(r).amplitude, m);
        tc.verifyEqual([lo up], m.fixtures.ci_predict_marginalised(r, :), 'AbsTol', 1e-9);
    end
end
end

function testSegmentFlip(tc)
% feat is natural order; the PCA basis is CSTd order; scores must use fliplr.
m = loadModel(tc, 'pam'); g = m.golden;
[~, ~, ~, info] = predict_capsule(g(1).feat, g(1).amplitude, m);
expected = (fliplr(g(1).feat) - m.pca_mu(:)') * m.pca_coeff;
tc.verifyEqual(info.pca_scores, expected, 'AbsTol', 1e-12);
p1 = predict_capsule(g(1).feat, g(1).amplitude, m);
p2 = predict_capsule(fliplr(g(1).feat), g(1).amplitude, m);
tc.verifyNotEqual(p1, p2);
end

function testMarginalisationShrinksTowardHalf(tc)
m = loadModel(tc, 'pam'); g = m.golden;
for r = 1:numel(g)
    p = predict_capsule(g(r).feat, g(r).amplitude, m);
    p0 = 1 / (1 + exp(-g(r).eta));
    tc.verifyTrue(abs(p - 0.5) <= abs(p0 - 0.5) + 1e-12);
    tc.verifyTrue(sign(p - 0.5) == sign(p0 - 0.5) || abs(p0 - 0.5) < 1e-12);
end
end

function testMonotoneInAmplitude(tc)
for s = tc.TestData.sets
    m = loadModel(tc, s{1}); g = m.golden;
    amps = 0.5:0.5:7; p = nan(size(amps));
    for a = 1:numel(amps), p(a) = predict_capsule(g(end).feat, amps(a), m); end
    tc.verifyTrue(all(diff(p) >= -1e-12), sprintf('%s: probability not monotone in amplitude', s{1}));
end
end

function testNaNFeaturePropagates(tc)
m = loadModel(tc, 'distance');
[p, lo, up] = predict_capsule(nan(1, 10), 3, m);
tc.verifyTrue(all(isnan([p lo up])));
end

function testInputValidation(tc)
m = loadModel(tc, 'pam');
tc.verifyError(@() predict_capsule(ones(1, 9), 3, m), ?MException);
tc.verifyError(@() predict_capsule(ones(1, 10), [1 2], m), ?MException);
tc.verifyError(@() predict_capsule(ones(1, 10), -1, m), ?MException);
end
