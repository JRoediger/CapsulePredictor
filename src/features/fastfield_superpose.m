function fiber_max = fastfield_superpose(B, W)
% FASTFIELD_SUPERPOSE  The fastfield superposition: per-fibre peak field of any contact weighting
% from a basis of per-contact fields (fastfield_basis).
%
%   fiber_max = fastfield_superpose(B, W)
%
%   B          basis from fastfield_basis (Ex, Ey, Ez [nNode x K], partialRows, partialNotFinite, idx)
%   W          [K x n] contact weights, one column per setting (a K-vector is one setting): the field
%              at a node is E = sum_k W(k) * E_k with E_k the contact's field at 1 mA, so W in mA gives
%              V/m at those currents, W as fractions of 1 mA gives V/m at 1 mA. Negative weights are
%              anodic contacts.
%   fiber_max  [10 x 100 x n] peak |E| per fibre, natural segment order Seg_I..Seg_X; 0 for a fibre
%              without a finite node
%
% A node enters a fibre's peak only if every contact with a non-zero weight is finite there (a
% contact with weight 0 never matters), exactly as the per-fibre loop of the original engine.
% Vectorised: one matrix product per component, the peak over a padded node index per fibre.
if isvector(W), W = W(:); end
W = double(W);
assert(size(W, 1) == B.K, 'fastfield_superpose:weights', 'W has %d rows, the basis %d contacts.', size(W, 1), B.K);
n = size(W, 2);
mag = sqrt((B.Ex * W) .^ 2 + (B.Ey * W) .^ 2 + (B.Ez * W) .^ 2);       % [nNode x n]
if ~isempty(B.partialRows)
    [r, j] = find((B.partialNotFinite * double(W ~= 0)) > 0);
    mag(sub2ind(size(mag), B.partialRows(r), j)) = NaN;
end
mag(end + 1, :) = NaN;                                                 % the padding row
nPad = size(B.idx, 1);
fm = zeros(1000, n);
chunk = max(1, floor(2e7 / numel(B.idx)));
for j0 = 1:chunk:n
    jj = j0:min(n, j0 + chunk - 1);
    V = reshape(mag(B.idx, jj), nPad, 1000, numel(jj));
    fm(:, jj) = reshape(max(V, [], 1), 1000, numel(jj));               % max omits NaN
end
fm(isnan(fm)) = 0;
fiber_max = permute(reshape(fm, 100, 10, n), [2 1 3]);
end
