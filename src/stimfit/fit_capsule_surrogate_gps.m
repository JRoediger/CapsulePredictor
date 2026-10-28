function [gps, Rcorr] = fit_capsule_surrogate_gps(EstW_calib, Resid_calib)
% FIT_CAPSULE_SURROGATE_GPS  Fit one GP per tract (input = full estimated
% wPAM triplet, target = that tract's residual RealW-EstW) plus the
% empirical tract-residual correlation matrix, from calibration data.
%
% Shared by build_capsule_surrogate.m (initial fit from monrev) and
% update_capsule_surrogate_cache.m (incremental refit after a real
% bottom-up escalation), so there is exactly one implementation of the
% joint-GP-with-correlated-residuals approximation validated in
% project_optimizer_surrogate_caching_idea memory (per-tract independent
% GPs for query-dependent marginal variance, combined with a fixed
% empirical correlation matrix for the joint sampling covariance -- a
% tractable approximation to a full multi-task GP given MATLAB's fitrgp is
% single-output only).

nTracts = size(Resid_calib, 2);
gps = cell(1, nTracts);
for k = 1:nTracts
    gps{k} = fitrgp(EstW_calib, Resid_calib(:,k), 'BasisFunction','constant', ...
        'KernelFunction','ardsquaredexponential', 'Standardize', true);
end

Rcorr = corr(Resid_calib, 'rows','complete');
Rcorr(isnan(Rcorr)) = 0;
end
