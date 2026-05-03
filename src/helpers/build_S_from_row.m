function S = build_S_from_row(row, stimLabel, options)
% BUILD_S_FROM_ROW  Translate a StimTable row into a Lead-DBS S struct.
%
% Each StimTable row stimulates a single hemisphere monopolarly using one
% source. Contact percentages and IPG sum to 0 within the row (validated
% upstream). Polarity convention: negative percent = cathode (pol=1),
% positive percent = anode (pol=2).
%
% Inputs
%   row        - struct or table row with fields: Hemisphere ('left'/'right'),
%                Amplitude_mA, PulseWidth_us, IPG, c1..ck (k = options.elspec.numContacts)
%   stimLabel  - stimulation label string used for the output folder
%   options    - options struct from build_options_for_pam (used only for
%                elspec.numContacts to size contact loops)
%
% Output
%   S          - Lead-DBS stimulation struct ready for ea_genvat_butenko.

if istable(row)
    row = table2struct(row);
end

nC = options.elspec.numContacts;
S  = ea_initializeS(stimLabel, options);
S.model = 'OSS-DBS (Butenko 2020)';

side = lower(char(string(row.Hemisphere)));
assert(any(strcmp(side, {'left','right'})), 'Hemisphere must be ''left''/''right''');

if strcmp(side, 'right')
    src = 'Rs1';
    activeIdx = 1;
else
    src = 'Ls1';
    activeIdx = 2;
end

amp = double(row.Amplitude_mA);
pw  = double(row.PulseWidth_us);

% Contact percentages and IPG.
for k = 1:nC
    pct = double(row.(sprintf('c%d', k)));
    S.(src).(sprintf('k%d', k)).perc = abs(pct);
    if pct < 0
        S.(src).(sprintf('k%d', k)).pol = 1;   % cathode
    elseif pct > 0
        S.(src).(sprintf('k%d', k)).pol = 2;   % anode
    else
        S.(src).(sprintf('k%d', k)).pol = 0;   % off
    end
    S.(src).(sprintf('k%d', k)).imp = 1;
end

ipgPct = double(row.IPG);
S.(src).case.perc = abs(ipgPct);
if ipgPct < 0
    S.(src).case.pol = 1;
elseif ipgPct > 0
    S.(src).case.pol = 2;
else
    S.(src).case.pol = 0;
end

S.(src).amp        = amp;
S.(src).va         = 2;        % 2 = current control (training-time default)
S.(src).pulseWidth = pw;

% S.amplitude / S.activecontacts are cells indexed [right, left] -> 1..2.
ampCell = {[0 0 0 0], [0 0 0 0]};
ampCell{activeIdx}(1) = amp;
S.amplitude = ampCell;

contactsActive = false(1, nC);
for k = 1:nC
    if double(row.(sprintf('c%d', k))) ~= 0
        contactsActive(k) = true;
    end
end
acCell = {false(1, nC), false(1, nC)};
acCell{activeIdx} = contactsActive;
S.activecontacts = acCell;

S.active = [strcmp(side,'right'), strcmp(side,'left')];
S.sources = 1:4;
end
