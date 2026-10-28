function T = stimtable_resetrow(T, r)
% STIMTABLE_RESETROW  Clear outputs and provenance of row r so that the row
% is recomputed on the next Run (used after an input cell was edited and
% by stimtable_newrow).
%
%   T = stimtable_resetrow(T, r)

[~, cols] = stimtable_create(stimtable_numcontacts(T));
T{r, cols.output} = nan(1, numel(cols.output));
for p = cols.provenance
    name = p{1};
    switch name
        case 'Runtime_min'
            T{r, name} = NaN;
        case 'FeatureUnit'
            if isundefined(T.FeatureSet(r))
                T{r, name} = string(missing);
            else
                T{r, name} = string(stimtable_featuresets(char(T.FeatureSet(r))).unit);
            end
        otherwise
            T{r, name} = string(missing);
    end
end
end
