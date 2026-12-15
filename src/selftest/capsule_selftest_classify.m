function [status, label] = capsule_selftest_classify(dp, df, tol)
% CAPSULE_SELFTEST_CLASSIFY  Grade one end-to-end self-test row against its stored expectation.
%
%   [status, label] = capsule_selftest_classify(dp, df, tol)
%
%   dp   deviation to grade: max of |probability - expected| and the CI-bound deviations
%        (capsule_selftest_deviation)
%   df   max |feature - expected feature| over the 10 segments
%   tol  struct from the expectations file: prob_pass, prob_fail, feat_abs
%          dp <= prob_pass -> 'pass' ('perfect'),  dp <= prob_fail -> 'warn' ('imperfect fit'),
%          otherwise 'fail'. A feature deviation above feat_abs fails the row.

passAt = tol.prob_pass; failAt = tol.prob_fail;
if ~(df <= tol.feat_abs) || ~(dp <= failAt)          % NaN counts as a failure
    status = 'fail'; label = 'fail';
elseif dp <= passAt
    status = 'pass'; label = 'perfect';
else
    status = 'warn'; label = 'imperfect fit';
end
end
