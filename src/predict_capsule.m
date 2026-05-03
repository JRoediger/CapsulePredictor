function [prob, ciLow, ciUp] = predict_capsule(wPAM, amplitude, model)
% PREDICT_CAPSULE  Predict motor side-effect probability + 95% CI (postop).
%
% Mirrors the prediction-table construction in predict_core.m but uses
% MATLAB's predict(...,'Alpha',0.05) for the Wald CI (link-scale CI mapped
% back to probability scale). cond is pinned to 1 (postoperative) — this
% toolbox is validated for postop electrodes only.
%
% Inputs
%   wPAM      - (1 x 10) Firmin-weighted PAM activation per CST segment in
%               natural segment order (Seg_I -> wPAM(1), ..., Seg_X -> wPAM(10)).
%               The trained-model PCA basis is in reverse order (CSTd_1 = Seg_X,
%               ..., CSTd_10 = Seg_I); the flip is applied inside this function.
%   amplitude - scalar amplitude in mA.
%   model     - struct loaded from trained_model.mat with fields:
%                 .glme, .pca_coeff, .pca_mu
%
% Outputs
%   prob, ciLow, ciUp  - all scalars in [0,1].

assert(isvector(wPAM) && numel(wPAM) == 10, 'wPAM must be 1x10');
assert(isscalar(amplitude), 'amplitude must be scalar');

% Flip segment order -> CSTd basis: CSTd_k = Seg_(11-k).
wPAM_cstd = fliplr(wPAM(:)');
pam_pc = (wPAM_cstd - model.pca_mu) * model.pca_coeff;

T = table();
T.ClinAny    = 0;          % dummy response, ignored on prediction
T.cond       = 1;          % postoperative (pinned)
T.Amplitude  = amplitude;
T.PCAtract_1 = pam_pc(1);
T.PCAtract_2 = pam_pc(2);
T.PCAtract_3 = pam_pc(3);
T.PCAtract_4 = pam_pc(4);

[prob, prob_ci] = predict(model.glme, T, 'Conditional', false, 'Alpha', 0.05);
ciLow = prob_ci(1);
ciUp  = prob_ci(2);
end
