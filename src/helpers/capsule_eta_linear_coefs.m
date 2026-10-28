function Apc = capsule_eta_linear_coefs(amplitude, model)
% CAPSULE_ETA_LINEAR_COEFS  Coefficient vector such that predict_capsule_reduced's
% pre-sigmoid linear predictor eta = pam_pc * Apc' + (a constant, for fixed
% amplitude), where pam_pc = (wPAM - model.pca_mu) * model.pca_coeff.
%
% Valid ONLY if the model has no PC-PC interaction terms (e.g. no
% "PCAtract_1:PCAtract_2"), i.e. eta is genuinely affine in wPAM for a
% fixed amplitude -- confirmed true for trained_model_reduced_diam4_IVVII.mat
% (terms are (Intercept), Amplitude, cond, PCAtract_1/2/3, Amplitude:cond,
% cond:PCAtract_1/2/3 -- every term has at most one PCAtract_k factor).
% Errors loudly rather than silently approximating if a future retrain
% ever violates this. See project_optimizer_surrogate_caching_idea memory
% for the derivation and why this replaces Monte Carlo sampling for
% flip-probability estimation: since a Gaussian wPAM implies an EXACTLY
% Gaussian eta under this affine map, flip-probability has a closed form
% (normcdf), not merely an approximation of the sampling-based estimate.
%
% Inputs
%   amplitude - scalar amplitude in mA (Amplitude terms are constants at
%               this point, not part of the wPAM-gradient)
%   model     - trained_model_reduced_diam4_IVVII.mat contents
%
% Output
%   Apc - (1 x nPC) row vector, nPC = numel(model.pca_mu)

names = model.glme_coef_names;
nPC = numel(model.pca_mu);
Apc = zeros(1, nPC);

for j = 1:numel(names)
    name = names{j};
    if strcmp(name, '(Intercept)')
        continue;   % constant term, doesn't affect the wPAM-gradient
    end
    parts = strsplit(name, ':');
    constFactor = 1;
    pcIdx = 0;
    pcCount = 0;
    for k = 1:numel(parts)
        pn = parts{k};
        if strcmp(pn, 'cond')
            % constFactor unchanged (cond always evaluates to 1)
        elseif strcmp(pn, 'Amplitude')
            constFactor = constFactor * amplitude;
        elseif startsWith(pn, 'PCAtract_')
            pcIdx = str2double(pn(10:end));
            pcCount = pcCount + 1;
        else
            error('capsule_eta_linear_coefs:unknownTerm', 'Unknown predictor term "%s".', pn);
        end
    end
    if pcCount > 1
        error('capsule_eta_linear_coefs:nonlinearTerm', ...
            ['Term "%s" has multiple PCAtract factors -- eta is NOT affine in wPAM ' ...
             'for this model, so the closed-form flip-probability is invalid. ' ...
             'Use Monte Carlo sampling instead for this model.'], name);
    end
    if pcCount == 1
        Apc(pcIdx) = Apc(pcIdx) + constFactor * model.glme_coef(j);
    end
    % pcCount==0 terms (e.g. Amplitude, Amplitude:cond) are constants,
    % folded into eta's intercept -- not needed here since mean_eta is
    % obtained directly from the already-computed point probability.
end
end
