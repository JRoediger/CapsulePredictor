function [T, cols] = stimtable_create(numContacts)
% STIMTABLE_CREATE  Build an empty StimTable (schema 2.0) for a given electrode.
%
%   [T, cols] = stimtable_create(numContacts)
%
% Schema (one row = one stimulation setting evaluated with one feature set)
%   Inputs      Hemisphere (categorical {'left','right'}), Amplitude_mA,
%               PulseWidth_us (default 60), IPG (case fraction in %),
%               c1..cK (contact fractions in %, K = numContacts),
%               FeatureSet (categorical {'pam','vta','efield','distance'})
%   Outputs     PredictedProb, CI_lower, CI_upper (marginalised probability
%               and 95% CI), PLIC_I..PLIC_X (the ten per-segment features in natural
%               segment order; their meaning is given by FeatureUnit).
%               All NaN when a feature engine declines a row (e.g. distance
%               with more than one active contact or an anodic contact).
%   Provenance  FeatureUnit, ToolboxVersion, ModelHash, EnvVersion,
%               LeadDBSCommit, Timestamp (strings), Runtime_min (double)
%
% cols is a struct of column-name groups used by the GUI and the validator:
%   cols.input, cols.contacts, cols.plic, cols.output, cols.provenance
%
% The ten feature columns keep the PLIC_I..PLIC_X names of CapsulePredictor
% 1.x for every feature set so that one StimTable.mat (Supplementary Text 2)
% can hold rows of different feature sets side by side; FeatureSet and
% FeatureUnit say what the numbers mean.

fsKeys = {stimtable_featuresets().key};

cols.contacts   = arrayfun(@(k) sprintf('c%d', k), 1:numContacts, 'UniformOutput', false);
cols.plic       = strcat({'PLIC_'}, {'I','II','III','IV','V','VI','VII','VIII','IX','X'});
cols.input      = [{'Hemisphere','Amplitude_mA','PulseWidth_us','IPG'}, cols.contacts, {'FeatureSet'}];
cols.output     = [{'PredictedProb','CI_lower','CI_upper'}, cols.plic];
cols.provenance = {'FeatureUnit','ToolboxVersion','ModelHash','EnvVersion', ...
                   'LeadDBSCommit','Timestamp','Runtime_min'};

vars  = [cols.input, cols.output, cols.provenance];
types = [{'categorical','double','double','double'}, ...
         repmat({'double'}, 1, numContacts), {'categorical'}, ...
         repmat({'double'}, 1, numel(cols.output)), ...
         repmat({'string'}, 1, numel(cols.provenance) - 1), {'double'}];

T = table('Size', [0, numel(vars)], 'VariableTypes', types, 'VariableNames', vars);
% Declare the categories up front so the uitable dropdowns list every option
% even when the table is empty.
T.Hemisphere = categorical(T.Hemisphere, {'left','right'});
T.FeatureSet = categorical(T.FeatureSet, fsKeys);
end
