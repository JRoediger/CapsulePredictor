function [T, migrated] = stimtable_migrate(T, numContacts)
% STIMTABLE_MIGRATE  Upgrade a StimTable written by CapsulePredictor 1.x to
% the 2.0 schema. Idempotent: a 2.0 table is returned unchanged.
%
%   [T, migrated] = stimtable_migrate(T, numContacts)
%
% 1.x tables have no FeatureSet or provenance columns. Every 1.x row was a
% PAM row, so FeatureSet becomes 'pam', FeatureUnit the PAM unit and the
% provenance strings "unknown (CapsulePredictor 1.x)". Computed predictions
% and PLIC_* values are kept. Columns the 2.0 schema does not know are
% dropped with a warning.

[Tempty, cols] = stimtable_create(numContacts);
required    = Tempty.Properties.VariableNames;
have        = T.Properties.VariableNames;
missingCols = setdiff(required, have, 'stable');
extraCols   = setdiff(have, required, 'stable');
migrated    = ~isempty(missingCols) || ~isempty(extraCols);
if ~migrated
    return
end
if ~isempty(extraCols)
    warning('stimtable_migrate:dropped', ...
        'Dropping unknown StimTable column(s): %s', strjoin(extraCols, ', '));
end

n = height(T);
if n == 0
    T = Tempty;
    return
end
fsKeys = {stimtable_featuresets().key};
Tnew   = repmat(stimtable_newrow(numContacts, 'right', 'pam'), n, 1);

for v = required
    name = v{1};
    if ~ismember(name, have)
        if ismember(name, cols.provenance) && ~ismember(name, {'FeatureUnit','Runtime_min'})
            Tnew.(name) = repmat("unknown (CapsulePredictor 1.x)", n, 1);
        end
        continue   % other missing columns keep the new-row defaults
    end
    col = T.(name);
    switch name
        case 'Hemisphere'
            col = categorical(cellstr(string(col)), {'left','right'});
        case 'FeatureSet'
            col = categorical(cellstr(string(col)), fsKeys);
        otherwise
            if ismember(name, cols.provenance) && ~strcmp(name, 'Runtime_min')
                col = string(col);
            else
                col = double(col);
            end
    end
    Tnew.(name) = reshape(col, n, 1);
end

% Rows without a prediction get clean provenance so they look like new rows.
for r = find(isnan(Tnew.PredictedProb))'
    Tnew = stimtable_resetrow(Tnew, r);
end
T = Tnew;
end
