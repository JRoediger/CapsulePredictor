function [prob, ciLow, ciUp, info] = predict_capsule(feat, amplitude, model)
% PREDICT_CAPSULE  Postoperative motor side-effect probability + 95% CI from
% a compact CapsPAM model (pam / vta / efield / distance).
%
%   [prob, ciLow, ciUp, info] = predict_capsule(feat, amplitude, model)
%
% Inputs
%   feat      - (1 x 10) feature vector in NATURAL segment order
%               (Seg_I -> feat(1), ..., Seg_X -> feat(10)), as returned by the
%               feature engines in src/features/. Units per feature set:
%               pam/vta percent, efield V/m, distance mm.
%   amplitude - scalar stimulation amplitude [mA]
%   model     - struct from reference_data/models/<featureset>.mat:
%               feature_set, glme_coef, glme_coef_names, glme_cov, re_cov,
%               re_cov_names, marginalizeRE, marginalize_method, pca_coeff,
%               pca_mu, feature_recipe, metadata, golden
%
% Outputs
%   prob, ciLow, ciUp - scalars in [0, 1]
%   info              - struct: eta, se, eta_ci, re_var, pca_scores,
%                       feature_set, ci_quantile, df
%
% What happens, in the order CapsPAM does it (predict_core.m,
% run_looAnalysis.m / marginalise_over_re):
%   1. Segment order: the model's PCA basis is in CapsPAM's CSTd order,
%      CSTd_k = Seg_(11-k); feat is flipped before projection. This is the
%      convention of CapsulePredictor 1.x and is kept unchanged.
%   2. PCA scores = (feat_cstd - pca_mu) * pca_coeff.
%   3. Design row built from glme_coef_names with cond pinned to 1
%      (postoperative); eta = x * glme_coef; se = sqrt(x * glme_cov * x').
%   4. Link-scale CI: eta +/- q * se, with q = tinv(0.975, residual_df) or
%      norminv(0.975), whichever metadata.ci_quantile says reproduces
%      MATLAB's predict(glme, ..., 'Conditional', false) on the training
%      fit (recorded by CapsPAM's export script).
%   5. Population-average probability: eta and both bounds are integrated
%      over the (cond|hemID) random effect, variance
%      v = Psi11 + 2*Psi12 + Psi22 at cond = 1, by 40-node Gauss-Hermite
%      quadrature. This is the quantity the paper reports for a new patient;
%      evaluating at a zero random effect would be too extreme.
%
% The function is pure MATLAB, needs no toolbox beyond Statistics
% (tinv/norminv) and no Lead-DBS.

assert(isnumeric(feat) && isvector(feat) && numel(feat) == 10, 'feat must be a 1x10 numeric vector (Seg_I..Seg_X)');
assert(isscalar(amplitude) && isfinite(amplitude) && amplitude >= 0, 'amplitude must be a non-negative scalar [mA]');
required = {'glme_coef', 'glme_coef_names', 'glme_cov', 'pca_coeff', 'pca_mu', 're_cov'};
for r = required
    assert(isfield(model, r{1}), 'model is missing field "%s"', r{1});
end
if any(isnan(feat))
    % Feature engine declined the row (e.g. multi-contact distance). Propagate.
    prob = NaN; ciLow = NaN; ciUp = NaN;
    info = struct('eta', NaN, 'se', NaN, 'eta_ci', [NaN NaN], 're_var', NaN, 'pca_scores', nan(1, size(model.pca_coeff, 2)), ...
        'feature_set', local_feature_set(model), 'ci_quantile', '', 'df', NaN);
    return
end

COND = 1;   % postoperative; this toolbox is validated for postop electrodes only

% 1-2. Segment order flip + PCA projection (CSTd_k = Seg_(11-k)).
feat_cstd  = fliplr(double(feat(:)'));
pca_scores = (feat_cstd - double(model.pca_mu(:)')) * model.pca_coeff;

% 3. Design row and linear predictor.
x   = local_design_row(model.glme_coef_names, COND, double(amplitude), pca_scores);
eta = x * model.glme_coef(:);
se  = sqrt(x * model.glme_cov * x');

% 4. Link-scale CI quantile (reproduces the paper's predict() intervals).
alpha = 0.05; qtag = 'z'; df = NaN;
if isfield(model, 'metadata')
    if isfield(model.metadata, 'ci_alpha') && ~isempty(model.metadata.ci_alpha), alpha = model.metadata.ci_alpha; end
    if isfield(model.metadata, 'ci_quantile') && ~isempty(model.metadata.ci_quantile), qtag = char(model.metadata.ci_quantile); end
    if isfield(model.metadata, 'residual_df'), df = double(model.metadata.residual_df); end
end
if strcmp(qtag, 't')
    assert(isfinite(df) && df > 0, 'model.metadata.residual_df needed for the t quantile');
    q = tinv(1 - alpha/2, df);
else
    q = norminv(1 - alpha/2);
end
etaLo = eta - q * se;
etaHi = eta + q * se;

% 5. Marginalise over the hemisphere random effect.
use_marg = ~isempty(model.re_cov) && (~isfield(model, 'marginalizeRE') || logical(model.marginalizeRE));
if use_marg
    P = model.re_cov;
    if isequal(size(P), [2 2])                 % (cond|hemID): pooled models, variance of b0 + b1*cond
        v = P(1,1) + 2*COND*P(1,2) + COND^2*P(2,2);
    elseif isscalar(P)                         % (1|hemID): postop-only models, intercept variance
        v = P(1,1);
    else
        error('predict_capsule:reCov', 're_cov must be 2x2 [(Intercept), cond] or 1x1 [(Intercept)]');
    end
    prob  = local_gh(eta,   v);
    ciLow = local_gh(etaLo, v);
    ciUp  = local_gh(etaHi, v);
else
    warning('predict_capsule:noMarginalisation', ...
        'Model carries no random-effects covariance; probabilities are evaluated at a zero random effect and will be too extreme.');
    v = 0;
    prob  = 1 / (1 + exp(-eta));
    ciLow = 1 / (1 + exp(-etaLo));
    ciUp  = 1 / (1 + exp(-etaHi));
end

info = struct('eta', eta, 'se', se, 'eta_ci', [etaLo etaHi], 're_var', v, 'pca_scores', pca_scores, ...
    'feature_set', local_feature_set(model), 'ci_quantile', qtag, 'df', df);
end


function x = local_design_row(coef_names, cond, amplitude, pca_scores)
% One design row in the order of coef_names. Supports '(Intercept)', 'cond',
% 'Amplitude', 'PCAtract_<k>' and colon-separated interactions of those, in
% any order (MATLAB names them 'Amplitude:cond', 'cond:PCAtract_1', ...).
p = numel(coef_names);
x = ones(1, p);
for j = 1:p
    name = char(coef_names{j});
    if strcmp(name, '(Intercept)'), continue; end
    parts = strsplit(name, ':');
    v = 1;
    for k = 1:numel(parts)
        v = v * local_term(parts{k}, cond, amplitude, pca_scores);
    end
    x(j) = v;
end
end


function v = local_term(name, cond, amplitude, pca_scores)
if strcmp(name, 'cond')
    v = double(cond);
elseif strcmp(name, 'Amplitude')
    v = amplitude;
elseif startsWith(name, 'PCAtract_')
    k = str2double(name(10:end));
    assert(k >= 1 && k <= numel(pca_scores), 'PCAtract_%d exceeds the PCA basis', k);
    v = pca_scores(k);
else
    error('predict_capsule:unknownTerm', 'Unknown predictor term "%s".', name);
end
end


function p = local_gh(eta, v)
% E_b[ logistic(eta + b) ], b ~ N(0, v), by 40-node Gauss-Hermite quadrature.
% Node/weight construction and summation order are identical to CapsPAM's
% predict_core/marginalise_eta and run_looAnalysis/local_gh, so the result
% is bit-identical to the paper's pipeline. The nodes are computed once per
% session (StimFit calls this inside its constraint, thousands of times).
persistent x w
n = 40;
if isempty(x)
    i = 1:n-1;
    a = sqrt(i / 2);
    J = diag(a, 1) + diag(a, -1);
    [V, D] = eig(J);
    [x, s] = sort(diag(D));
    w = (V(1, s) .^ 2)' * sqrt(pi);
end
sd = sqrt(max(v, 0));
p = zeros(size(eta));
for k = 1:n
    p = p + (w(k) / sqrt(pi)) * (1 ./ (1 + exp(-(eta + sqrt(2) * sd * x(k)))));
end
p = min(max(p, 0), 1);
end


function fs = local_feature_set(model)
if isfield(model, 'feature_set'), fs = char(model.feature_set); else, fs = 'unknown'; end
end
