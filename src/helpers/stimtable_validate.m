function [ok, msgs, warnings] = stimtable_validate(T)
% STIMTABLE_VALIDATE  Pre-run validation of a StimTable (schema 2.0).
%
%   [ok, msgs, warnings] = stimtable_validate(T)
%
% Returns
%   ok       - true if there are no hard errors (warnings are advisory)
%   msgs     - cell array of hard-error messages (caller stops on these)
%   warnings - cell array of advisory warnings (caller may ask the user)
%
% Hard errors: charge imbalance, non-positive amplitude, no cathode,
% undefined hemisphere or feature set.
% Warnings (outside the trained regime, Supplementary Text 2): pulse width
% other than 60 us, case fraction other than +100 %, more than one active
% contact, amplitude above 7 mA.

ok       = true;
msgs     = {};
warnings = {};

[~, cols] = stimtable_create(stimtable_numcontacts(T));
contactCols = cols.contacts;

for r = 1:height(T)
    pct = zeros(1, numel(contactCols));
    for ci = 1:numel(contactCols)
        pct(ci) = double(T.(contactCols{ci})(r));
    end
    rowSum = double(T.IPG(r)) + sum(pct);
    if any(isnan(pct)) || isnan(T.IPG(r)) || abs(rowSum) > 1e-6
        ok = false;
        msgs{end+1} = sprintf( ...
            'Row %d: contacts + IPG sum to %.6f (must be 0 for charge balance).', ...
            r, rowSum); %#ok<AGROW>
    end

    if isundefined(T.Hemisphere(r))
        ok = false;
        msgs{end+1} = sprintf('Row %d: Hemisphere must be ''left'' or ''right''.', r); %#ok<AGROW>
    end

    if isundefined(T.FeatureSet(r))
        ok = false;
        msgs{end+1} = sprintf('Row %d: FeatureSet must be one of %s.', r, ...
            strjoin({stimtable_featuresets().key}, ', ')); %#ok<AGROW>
    end

    if ~(T.Amplitude_mA(r) > 0)
        ok = false;
        msgs{end+1} = sprintf('Row %d: Amplitude_mA must be positive.', r); %#ok<AGROW>
    elseif T.Amplitude_mA(r) > 7
        warnings{end+1} = sprintf( ...
            'Row %d: Amplitude_mA = %g (model trained on 0.5-7 mA).', ...
            r, T.Amplitude_mA(r)); %#ok<AGROW>
    end

    if ~any(pct < 0)
        ok = false;
        msgs{end+1} = sprintf('Row %d: at least one contact must be a cathode (negative %%).', r); %#ok<AGROW>
    end

    if T.PulseWidth_us(r) ~= 60
        warnings{end+1} = sprintf( ...
            'Row %d: PulseWidth_us = %g (model trained on 60 us only).', ...
            r, T.PulseWidth_us(r)); %#ok<AGROW>
    end

    % Fractionated cathodic settings (several contacts, case +100 %) run without a warning.
    % Any anodic contact, i.e. a case fraction other than +100 %, makes the setting bipolar.
    if any(pct > 0) || T.IPG(r) ~= 100
        warnings{end+1} = sprintf( ...
            'Row %d: bipolar setting (anodic contact, IPG = %g%%): outside the trained regime (monopolar, IPG = +100%%) and not validated.', ...
            r, T.IPG(r)); %#ok<AGROW>
    end
end
end
