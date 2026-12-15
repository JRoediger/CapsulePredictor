function p = capsule_prob(M, cdist)
% CAPSULE_PROB  Probability of a motor side effect (internal capsule) for contact currents -- the one
% function StimFit's side-effect constraint calls.
%
%   p = capsule_prob(M, cdist)
%
%   M      from capsule_load (one model, one patient hemisphere)
%   cdist  contact currents in mA, cathodic positive, the case as return: a K-vector (one setting)
%          or a [K x n] matrix (one setting per column, e.g. a whole monopolar review)
%   p      [1 x n] probability: the population average over hemispheres (the hemisphere random
%          effect integrated out), the quantity CapsulePredictor reports for a new patient
%
% Per setting: amplitude A = sum of the cathodic currents (positive entries; a negative entry is an
% anodic contact), weights cdist / A, the per-fibre peaks of the superposed field at 1 mA
% (fastfield_superpose), the model's ten-segment feature at A (aggregate_feature), the probability
% (predict_capsule). The CapsulePredictor GUI evaluates a StimTable row in the same functions
% (compute_feature_fastfield), so a row with the same weights gives the same number. Pure: no file
% access, no output.
%
% See also capsule_load, capsule_models.
if isvector(cdist) && numel(cdist) == M.numContacts, cdist = cdist(:); end
cdist = double(cdist);
assert(size(cdist, 1) == M.numContacts, 'capsule_prob:size', ...
    'cdist has %d rows, the lead %d contacts.', size(cdist, 1), M.numContacts);
A = sum(max(cdist, 0), 1);
W = cdist ./ A; W(:, A == 0) = 0;
fm = fastfield_superpose(M.basis, W);
n = size(cdist, 2); p = zeros(1, n);
for j = 1:n
    p(j) = predict_capsule(aggregate_feature(fm(:, :, j), A(j), M.reference_mA, M.family), A(j), M.model);
end
end
