function feat = segment_min_distance(segs, centroid)
% SEGMENT_MIN_DISTANCE  Minimum Euclidean distance from a point to each
% segment's streamline points.
%
%   feat = segment_min_distance(segs, centroid)
%
%   segs     {1 x nSeg} of [N x >=3] point arrays (x, y, z, ...), mm
%   centroid [1 x 3] mm
%   feat     [1 x nSeg] mm, feat(k) = min over points of segs{k} of the
%            Euclidean distance to centroid
%
% Provenance: CapsPAM supp_distance_tip_correction_features.m,
% overview.(dist_k) = min(vecnorm(segs_native{k}(:,1:3) - centroid, 2, 2)).
% The subtraction is done in the class of the segment points (single for
% the cached PLIC segments), as in CapsPAM, so training distances are
% reproduced exactly; the result is returned as double.

centroid = double(centroid(:)');
assert(numel(centroid) == 3, 'centroid must be 1x3');
feat = nan(1, numel(segs));
for k = 1:numel(segs)
    pts = segs{k}(:, 1:3);
    feat(k) = double(min(vecnorm(pts - centroid, 2, 2)));
end
end
