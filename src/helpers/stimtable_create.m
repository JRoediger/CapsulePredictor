function T = stimtable_create(numContacts)
% STIMTABLE_CREATE  Build an empty StimTable schema for a given electrode.
%
% Schema:
%   Hemisphere (categorical {'left','right'}), Amplitude_mA (double),
%   PulseWidth_us (double, default 60), IPG (double),
%   c1..cK (double percent, K = numContacts),
%   PredictedProb / CI_lower / CI_upper (double, NaN until Run),
%   PLIC_I .. PLIC_X (double, NaN until Run; one column per CST segment).

contactVars = arrayfun(@(k) sprintf('c%d', k), 1:numContacts, 'UniformOutput', false);
plicVars    = strcat({'PLIC_'}, {'I','II','III','IV','V','VI','VII','VIII','IX','X'});

vars = [{'Hemisphere','Amplitude_mA','PulseWidth_us','IPG'}, contactVars, ...
        {'PredictedProb','CI_lower','CI_upper'}, plicVars];

types = [{'categorical','double','double','double'}, ...
         repmat({'double'}, 1, numContacts), ...
         {'double','double','double'}, ...
         repmat({'double'}, 1, numel(plicVars))];

T = table('Size', [0, numel(vars)], 'VariableTypes', types, 'VariableNames', vars);
% Declare both hemisphere categories so the uitable dropdown lists both
% options even when the table is empty / has only one value used so far.
T.Hemisphere = categorical(T.Hemisphere, {'left','right'});
end
