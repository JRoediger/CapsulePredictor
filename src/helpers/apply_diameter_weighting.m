function wPAM = apply_diameter_weighting(perDiamPAM, diameters)
% APPLY_DIAMETER_WEIGHTING  Collapse per-diameter PAM into a single CST profile.
%
% Standalone re-implementation of ApplyDiamWeightPAM that does not require
% the full settings.pamdata struct from the upstream training repo.
%
% Inputs
%   perDiamPAM - (nDiam x nSeg) percent activation, one row per simulated
%                axon diameter, one column per CST segment.
%   diameters  - (1 x nDiam) simulated axon diameters in microns
%                (e.g. 2:10 for the trained-model configuration).
%
% Output
%   wPAM       - (1 x nSeg) Firmin-weighted percent activation.
%
% Reference: Firmin L et al. (2014) — axon diameter histogram for the human
% lilac (corticospinal) bundle. Bin edges are midpoints between consecutive
% simulated diameters; the smallest and largest bins are open-ended (0 and
% 100 percent of fibres respectively, per the original implementation).

assert(size(perDiamPAM, 1) == numel(diameters), ...
    'perDiamPAM rows (%d) must match number of diameters (%d)', ...
    size(perDiamPAM, 1), numel(diameters));

if numel(diameters) == 1
    wPAM = perDiamPAM(:)';
    return
end

here = fileparts(mfilename('fullpath'));
firminMat = fullfile(here, '..', '..', 'reference_data', 'FirminLilacHistogram.mat');
s = load(firminMat);
hist = s.Firminlilachistogram1;   % col 1: upper edge (um), col 2: cum frac (%)

% Bin-edge midpoints between successive simulated diameters.
diamcutoff = movmean(diameters, 2, 'Endpoints', 'discard');

% Cumulative fibre fraction up to each interior cutoff.
fibdist_abs = zeros(1, numel(diamcutoff));
for ci = 1:numel(diamcutoff)
    fibdist_abs(ci) = sum(hist(hist(:, 1) < diamcutoff(ci), 2));
end

% Per-bin weights: prepend 0 (no fibres below smallest diameter), append
% 100 (all remaining fibres in the largest bin), then diff to per-bin shares.
fibdist = diff([0, fibdist_abs, 100]) / 100;

% Weighted sum across diameters: (1 x nDiam) * (nDiam x nSeg) -> (1 x nSeg).
wPAM = fibdist * perDiamPAM;
end
