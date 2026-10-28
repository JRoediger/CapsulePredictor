function [feat, info] = compute_feature_distance(row, patientDir, ctx)
% COMPUTE_FEATURE_DISTANCE  Ten-segment distance feature: minimum Euclidean
% distance [mm] from the active contact centre to each PLIC segment.
%
%   feat = compute_feature_distance(row, patientDir, ctx)
%
% feat (1 x 10), NATURAL order Seg_I..Seg_X, mm. No OSS-DBS run.
%
% Validity domain (training rows were monopolar single cathodes): the row
% must have exactly ONE non-zero contact and it must be cathodic (negative
% percent). Any other configuration (two or more active contacts, anodic
% contact) returns NaN(1,10) with a warning; predict_capsule then yields
% NaN for the row. The contact centre is reco.scrf.coords_mm{side}(k,:),
% Lead-DBS's contact centre in the pre-brainshift native space in which the
% PLIC segments are warped (CapsPAM supp_distance_tip_correction_features.m,
% postop branch: no tip correction).
%
% Provenance: CapsPAM scripts/supp_distance_tip_correction_features.m
% lines 72-76 and segment_min_distance.m (vendored formula).

if istable(row), row = table2struct(row); end
patientDir = char(patientDir); %#ok<NASGU>  (interface parity; ctx holds the reconstruction)

pct = zeros(1, ctx.numContacts);
for k = 1:ctx.numContacts, pct(k) = double(row.(sprintf('c%d', k))); end
active = find(pct ~= 0);

feat = nan(1, 10);
info = struct('contact', NaN, 'centroid', nan(1, 3), 'valid', false, 'segment_order', 'natural');
if numel(active) ~= 1
    warning('compute_feature_distance:multiContact', ...
        'Distance feature is defined for a single active contact only (row has %d active contacts); returning NaN.', numel(active));
    return
end
if pct(active) > 0
    warning('compute_feature_distance:anodicContact', ...
        'Distance feature is defined for a cathodic contact only (c%d = %+g %%); returning NaN.', active, pct(active));
    return
end
assert(ctx.hasScrf, 'compute_feature_distance:noScrf', ...
    'reco.scrf.coords_mm is missing for this hemisphere; the distance feature needs the pre-brainshift contact centres.');
coords = ctx.reco.scrf.coords_mm{ctx.sideIdx};
assert(size(coords, 1) >= active, 'reconstruction has %d contacts, row addresses c%d', size(coords, 1), active);

centroid = double(coords(active, :));
feat = segment_min_distance(ctx.segs_native, centroid);
info.contact = active; info.centroid = centroid; info.valid = true;
end
