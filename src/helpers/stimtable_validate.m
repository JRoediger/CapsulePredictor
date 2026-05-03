function [ok, msgs, warnings] = stimtable_validate(T)
% STIMTABLE_VALIDATE  Pre-run validation of a StimTable.
%
% Returns
%   ok       - true if there are no hard errors (warnings are advisory)
%   msgs     - cell array of hard-error messages (caller stops on these)
%   warnings - cell array of advisory warnings (caller may prompt user)

ok       = true;
msgs     = {};
warnings = {};

contactCols = T.Properties.VariableNames(startsWith(T.Properties.VariableNames, 'c'));
contactCols = contactCols(~ismember(contactCols, {'CI_lower','CI_upper'}));

for r = 1:height(T)
    rowSum = double(T.IPG(r));
    for ci = 1:numel(contactCols)
        rowSum = rowSum + double(T.(contactCols{ci})(r));
    end
    if abs(rowSum) > 1e-6
        ok = false;
        msgs{end+1} = sprintf( ...
            'Row %d: contacts + IPG sum to %.6f (must be 0 for charge balance).', ...
            r, rowSum); %#ok<AGROW>
    end

    if T.PulseWidth_us(r) ~= 60
        warnings{end+1} = sprintf( ...
            'Row %d: PulseWidth_us = %g (model trained on 60 us only).', ...
            r, T.PulseWidth_us(r)); %#ok<AGROW>
    end

    if T.IPG(r) ~= 100
        warnings{end+1} = sprintf( ...
            'Row %d: IPG = %g%% (model validated on monopolar IPG = +100%% only).', ...
            r, T.IPG(r)); %#ok<AGROW>
    end

    if T.Amplitude_mA(r) <= 0
        ok = false;
        msgs{end+1} = sprintf('Row %d: Amplitude_mA must be positive.', r); %#ok<AGROW>
    end
end
end
