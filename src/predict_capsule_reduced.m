function [prob, ciLow, ciUp] = predict_capsule_reduced(wPAM, amplitude, model)
% PREDICT_CAPSULE_REDUCED  Predict motor side-effect probability + 95% CI
% (postop) from the reduced 3-tract model (diam=4um, true segments
% [I,V,VII] -- see project_tract_label_mirroring_bug memory for why this
% is NOT [IV,VI,X]).
%
% Unlike predict_capsule.m (the full 10-segment model), wPAM here is
% ALREADY in the model's native training-column order (as produced by
% extract_reduced_plic_activations.m using the same `boundaries` ordering
% used at training time) -- no natural-segment-order flip is needed or
% applicable, since the reduced model was never given a natural-order
% convention to begin with.
%
% Inputs
%   wPAM      - (1 x 3) percent activation, in training column order
%               [Seg_VII, Seg_V, Seg_I] (i.e. numeric CSTd indices [4,6,10]).
%   amplitude - scalar amplitude in mA.
%   model     - struct loaded from trained_model_reduced_diam4_IVVII.mat
%               (same compact schema as predict_capsule.m's model, but
%               pca_coeff is 3x3 and pca_mu is 1x3).
%
% Outputs
%   prob, ciLow, ciUp - all scalars in [0,1].

assert(isvector(wPAM) && numel(wPAM) == numel(model.pca_mu), ...
    'wPAM must match model.pca_mu width (%d)', numel(model.pca_mu));
assert(isscalar(amplitude), 'amplitude must be scalar');

pam_pc = (wPAM(:)' - model.pca_mu) * model.pca_coeff;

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

eta   = x * model.glme_coef;
se    = sqrt(x * model.glme_cov * x');
z     = norminv(0.975);
etaLo = eta - z * se;
etaHi = eta + z * se;

prob  = 1 / (1 + exp(-eta));
ciLow = 1 / (1 + exp(-etaLo));
ciUp  = 1 / (1 + exp(-etaHi));
end


function v = eval_term(name, amplitude, pam_pc)
if strcmp(name, 'cond')
    v = 1;
elseif strcmp(name, 'Amplitude')
    v = amplitude;
elseif startsWith(name, 'PCAtract_')
    k = str2double(name(10:end));
    v = pam_pc(k);
else
    error('predict_capsule_reduced:unknownTerm', 'Unknown predictor term "%s".', name);
end
end
