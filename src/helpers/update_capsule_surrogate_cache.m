function cache = update_capsule_surrogate_cache(cache, wPAM_est, wPAM_real)
% UPDATE_CAPSULE_SURROGATE_CACHE  Append one new (estimated wPAM, real
% wPAM) pair from a just-completed real bottom-up escalation and refit the
% GPs + correlation matrix (fit_capsule_surrogate_gps.m) -- the "growing
% cache" feedback loop: every escalation makes the surrogate's density-
% aware uncertainty estimate a little more informed near that setting for
% the rest of the current optimizer run, including in previously-
% unexplored multipolar territory monrev never covered.
%
% Deliberately does NOT also refit the Phase-3 per-tract logistic
% (point-estimate) models here: doing so would require the escalated
% call's own per-fiber Axon_state ground truth (not just its aggregate
% wPAM), which estimateCapsuleProb_PAM does not currently return, and
% offline validation already found GP-based point-estimate correction to
% be a wash (MAE 2.94 -> 2.99pp) -- so this is deferred as low-value, not
% an oversight. See project_optimizer_surrogate_caching_idea memory.

resid = wPAM_real - wPAM_est;
if any(isnan(resid))
    return;   % incomplete evaluation (e.g. a tract with no valid fibers) -- skip this point rather than corrupt the calibration set
end

cache.EstW_calib  = [cache.EstW_calib;  wPAM_est(:)'];
cache.Resid_calib = [cache.Resid_calib; resid(:)'];

[cache.gps, cache.Rcorr] = fit_capsule_surrogate_gps(cache.EstW_calib, cache.Resid_calib);
end
