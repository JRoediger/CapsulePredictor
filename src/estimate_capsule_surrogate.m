function [pointEstProb, correctedProb, wPAM_est, flipProb, correctedW] = estimate_capsule_surrogate(cdist, amplitude, cache, pam_model, maxSideEffProb)
% ESTIMATE_CAPSULE_SURROGATE  Fast capsule side-effect estimate for a
% candidate current vector, using a pre-built per-patient/side surrogate
% cache (build_capsule_surrogate.m).
%
% Pipeline: per-fiber field via linear superposition of the cached
% per-contact unit fields -> per-tract MIXED-EFFECTS point-estimate wPAM
% (each fiber's activation probability uses a WEIGHTED BLEND of the
% active contacts' own effective [intercept,slope], weighted by each
% contact's share of the field at that fiber's peak point -- reduces
% exactly to a single contact's own curve in the monopolar case; see
% build_capsule_surrogate.m for why per-contact curves are needed at all)
% -> joint-GP residual correction (query-dependent per-tract marginal
% variance x fixed empirical tract-correlation matrix) -> EXACT closed-form
% flip-probability against maxSideEffProb (capsule_eta_linear_coefs.m):
% predict_capsule_reduced's linear predictor eta is affine in wPAM for a
% fixed amplitude (the model has no PC-PC interaction terms), so a
% Gaussian wPAM implies an EXACTLY Gaussian eta, giving flip-probability
% via a single normcdf call -- not an approximation of a Monte Carlo
% estimate, a replacement that is exact given the same Gaussian
% assumption on wPAM (this used to be a 2000-sample Monte Carlo; replaced
% since it was the dominant cost of the "fast" path and introduced
% RNG-driven noise between nearby fmincon evaluations).
%
% See project_optimizer_surrogate_caching_idea memory for the derivation
% and the validation confirming this matches the old Monte Carlo results.
%
% Inputs
%   cdist          - (nconts x 1) contact currents in mA, StimFit convention
%   amplitude      - scalar total amplitude in mA (sum(cdist))
%   cache          - from build_capsule_surrogate.m (or its runtime-updated copy)
%   pam_model      - trained_model_reduced_diam4_IVVII.mat contents
%   maxSideEffProb - current constraint threshold (options.maxse, annealed per round)
%
% Outputs
%   pointEstProb  - surrogate's raw point-estimate probability (uncorrected)
%   correctedProb - GP-residual-corrected probability (used as the constraint value)
%   wPAM_est      - (1 x nTracts) point-estimate wPAM triplet
%   flipProb      - closed-form P(true decision differs from correctedProb's)
%   correctedW    - (1 x nTracts) GP-corrected wPAM triplet

% 2026-08-07: match estimateCapsuleProb_PAM.m's defensive clip -- sqp's
% line search can push a candidate contact slightly negative near its
% lower bound (see that file's comment for the full mechanism/evidence).
% Kept consistent here so a candidate's fast-path estimate doesn't differ
% depending on whether it happens to also escalate.
cdist = max(cdist(:), 1e-6);

nTracts = numel(cache.tractNames);
fieldAtFibers = cache.FieldBasis * (cdist / cache.simAmp);

cdistRow = cdist(:)' / cache.simAmp;   % 1 x nconts, per-contact scaling factor

wPAM_est = nan(1, nTracts);
for k = 1:nTracts
    b = cache.boundaries(k);
    rows = find(cache.fiberID_all >= b.startIdx & cache.fiberID_all <= b.endIdx);
    tractFiberIDs = cache.fiberID_all(rows);
    tractField = fieldAtFibers(rows);
    uFids = unique(tractFiberIDs);
    mc = cache.tractModels.(cache.tractNames{k});   % struct: fixedIntercept, fixedSlope, contactCoefs (nconts x 2)

    probs = nan(numel(uFids), 1);
    for fi = 1:numel(uFids)
        inFiber = tractFiberIDs == uFids(fi);
        [maxVal, li] = max(tractField(inFiber));
        fiberRows = rows(inFiber);
        peakGlobalIdx = fiberRows(li);

        contrib = cache.FieldBasis(peakGlobalIdx, :) .* cdistRow;   % 1 x nconts, this fiber's peak field decomposed per contact
        contrib = max(contrib, 0);
        totalContrib = sum(contrib);
        if totalContrib <= 0
            b0 = mc.fixedIntercept; b1 = mc.fixedSlope;
        else
            w = contrib / totalContrib;
            b0 = w * mc.contactCoefs(:,1);
            b1 = w * mc.contactCoefs(:,2);
        end
        eta = b0 + b1 * maxVal;
        probs(fi) = 1 / (1 + exp(-eta));
    end
    wPAM_est(k) = 100 * mean(probs);
end

pointEstProb = predict_capsule_reduced(wPAM_est, amplitude, pam_model);

muResid = nan(1, nTracts); sdResid = nan(1, nTracts);
for k = 1:nTracts
    [muResid(k), sdResid(k)] = predict(cache.gps{k}, wPAM_est);
end
Sigma = diag(sdResid) * cache.Rcorr * diag(sdResid);
Sigma = (Sigma + Sigma') / 2;
[~, posdef] = chol(Sigma);
if posdef ~= 0
    Sigma = Sigma + eye(nTracts) * 1e-6;
end

correctedW = wPAM_est + muResid;
correctedProb = predict_capsule_reduced(correctedW, amplitude, pam_model);

% Exact closed-form flip-probability (replaces Monte Carlo sampling).
Apc = capsule_eta_linear_coefs(amplitude, pam_model);
A_W = (pam_model.pca_coeff * Apc')';   % 1 x nTracts, d(eta)/d(wPAM) at fixed amplitude
var_eta = A_W * Sigma * A_W';          % scalar
var_eta = max(var_eta, 1e-12);         % numerical floor

mean_eta = log(correctedProb / (1 - correctedProb));
logit_maxse = log(maxSideEffProb / (1 - maxSideEffProb));

s = sign(correctedProb - maxSideEffProb);
if s == 0, s = 1; end   % exactly at the boundary: either sign gives normcdf(0)=0.5, arbitrary choice
flipProb = normcdf(-s * (mean_eta - logit_maxse) / sqrt(var_eta));
end
