function [prob, ciLow, ciUp] = predict_capsule(wPAM, amplitude, model)
% PREDICT_CAPSULE  Predict motor side-effect probability + 95% CI (postop).
%
% Builds the design matrix directly from the compact model's coefficient
% name list (same approach as CapsPAM's predict_core.m/build_design), then
% computes a link-scale Wald CI via the delta method using model.glme_cov.
% This avoids depending on a live GeneralizedLinearMixedModel object, whose
% .Variables property embeds the full (patient-level) training table.
% cond is pinned to 1 (postoperative) — this toolbox is validated for
% postop electrodes only.
%
% Inputs
%   wPAM      - (1 x 10) Firmin-weighted PAM activation per CST segment in
%               natural segment order (Seg_I -> wPAM(1), ..., Seg_X -> wPAM(10)).
%               The trained-model PCA basis is in reverse order (CSTd_1 = Seg_X,
%               ..., CSTd_10 = Seg_I); the flip is applied inside this function.
%   amplitude - scalar amplitude in mA.
%   model     - struct loaded from trained_model.mat (compact schema, see
%               CapsPAM README) with fields:
%                 .glme_coef       (p x 1)  fixed-effect estimates
%                 .glme_coef_names (p x 1)  cell array of coefficient names
%                 .glme_cov        (p x p)  covariance of the estimates
%                 .pca_coeff       (10 x 4) PCA loading matrix
%                 .pca_mu          (1 x 10) PCA mean vector
%
% Outputs
%   prob, ciLow, ciUp  - all scalars in [0,1].

assert(isvector(wPAM) && numel(wPAM) == 10, 'wPAM must be 1x10');
assert(isscalar(amplitude), 'amplitude must be scalar');

% Flip segment order -> CSTd basis: CSTd_k = Seg_(11-k).
wPAM_cstd = fliplr(wPAM(:)');
pam_pc = (wPAM_cstd - model.pca_mu) * model.pca_coeff;

% Build the one-row design vector in the order of model.glme_coef_names
% (cond pinned to 1 -- postoperative).
names = model.glme_coef_names;
p = numel(names);
x = ones(1, p);
for j = 1:p
    name = names{j};
    if strcmp(name, '(Intercept)')
        continue;
    end
    parts = strsplit(name, ':');
    v = 1;
    for k = 1:numel(parts)
        v = v * eval_term(parts{k}, amplitude, pam_pc);
    end
    x(j) = v;
end

% Link-scale linear predictor + Wald CI via the delta method.
eta   = x * model.glme_coef;
se    = sqrt(x * model.glme_cov * x');
z     = norminv(0.975);   % 95% CI
etaLo = eta - z * se;
etaHi = eta + z * se;

prob  = 1 / (1 + exp(-eta));
ciLow = 1 / (1 + exp(-etaLo));
ciUp  = 1 / (1 + exp(-etaHi));
end


function v = eval_term(name, amplitude, pam_pc)
if strcmp(name, 'cond')
    v = 1;   % postoperative, pinned
elseif strcmp(name, 'Amplitude')
    v = amplitude;
elseif startsWith(name, 'PCAtract_')
    k = str2double(name(10:end));
    v = pam_pc(k);
else
    error('predict_capsule:unknownTerm', 'Unknown predictor term "%s".', name);
end
end
