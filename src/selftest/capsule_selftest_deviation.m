function [dev, dp, dci, df] = capsule_selftest_deviation(result, expected)
% CAPSULE_SELFTEST_DEVIATION  Deviation of one end-to-end row from its stored expectation.
%
%   [dev, dp, dci, df] = capsule_selftest_deviation(result, expected)
%
%   result, expected  structs with prob, ci_low, ci_up and feat (1x10)
%   dp   |prob - expected.prob|
%   dci  largest deviation of the two CI bounds (0 when the expectation carries no CI)
%   df   max |feat - expected.feat| over the 10 segments
%   dev  max(dp, dci): the probability deviation the row is graded on
%        (capsule_selftest_classify), so a changed confidence interval fails like a changed
%        probability.
%   NaN in any compared value propagates to dev / df, so capsule_selftest_classify fails the row.

dp = abs(result.prob - expected.prob);
dci = 0;
if isfield(expected, 'ci_low') && isfield(expected, 'ci_up')
    d = abs([result.ci_low - expected.ci_low, result.ci_up - expected.ci_up]);
    dci = max(d);
    if any(isnan(d)), dci = NaN; end   % max() skips NaN; a missing bound must fail the row
end
df = max(abs(result.feat(:) - expected.feat(:)));
if any(isnan(result.feat(:))), df = NaN; end
dev = max(dp, dci);
if isnan(dp) || isnan(dci), dev = NaN; end
end
