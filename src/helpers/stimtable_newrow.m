function R = stimtable_newrow(numContacts, side, featureSet)
% STIMTABLE_NEWROW  One default StimTable row (schema 2.0) with empty outputs.
%
%   R = stimtable_newrow(numContacts, side, featureSet)
%
% side        'left' | 'right'   (default 'right')
% featureSet  registry key       (default 'pam')
%
% Amplitude is 0 (the validator refuses to run such a row), pulse width is
% 60 us, IPG +100 %, all contacts 0 %. Outputs are NaN, provenance strings
% are missing, FeatureUnit is filled from the registry.

if nargin < 2 || isempty(side),       side = 'right';     end
if nargin < 3 || isempty(featureSet), featureSet = 'pam'; end
fs     = stimtable_featuresets(featureSet);
fsKeys = {stimtable_featuresets().key};

[R, cols] = stimtable_create(numContacts);
nProv = numel(cols.provenance);           % FeatureUnit ... Timestamp, Runtime_min
vals  = [{categorical({side}, {'left','right'}), 0, 60, 100}, ...
         num2cell(zeros(1, numContacts)), ...
         {categorical({fs.key}, fsKeys)}, ...
         num2cell(nan(1, numel(cols.output))), ...
         {string(fs.unit)}, repmat({string(missing)}, 1, nProv - 2), {NaN}];
R(1, :) = vals;
end
