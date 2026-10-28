function fs = stimtable_featuresets(key)
% STIMTABLE_FEATURESETS  Registry of the feature sets CapsulePredictor can
% compute and predict from (interface contract, FINALIZATION_PLAN.md).
%
%   fs = stimtable_featuresets()      % struct array, all feature sets, primary first
%   fs = stimtable_featuresets(key)   % one entry; key in {'pam','vta','efield','distance'}
%
% Fields
%   key            short identifier; equals the StimTable FeatureSet value and
%                  the model file name reference_data/models/<key>.mat
%   label          text shown in the GUI dropdown
%   unit           meaning of the ten PLIC_I..PLIC_X columns for this set
%   runtimeHint    per-row runtime shown next to the dropdown and in the
%                  progress dialog
%   needsOSS       true if the engine runs OSS-DBS (pinned conda env required)
%   takesStimLabel true if the engine signature is (row, stimLabel, patientDir, ctx);
%                  false for (row, patientDir, ctx)
%   engine         function handle of the feature engine in src/features/
%
% All engines return a 1x10 vector in natural segment order Seg_I..Seg_X
% (anteromedial to posterolateral), see Methods 4.5 of Roediger et al. 2026.
%
% Runtime hints: the PAM figure is the one promised in Supplementary Text 2.
% The E-field/VTA figure is an estimate (one OSS-DBS field solve, no axon
% models) to be confirmed on the reference workstation in the integration
% chat. Runtimes measured in the 2.0.0 release validation (docs/VALIDATION.md).

persistent REG
if isempty(REG)
    REG = struct( ...
        'key',            {'pam', 'vta', 'efield', 'distance'}, ...
        'label',          {'PAM: % activated fibres per segment (primary)', ...
                           'VTA: % fibres with peak E-field >= 200 V/m', ...
                           'E-field: mean per-fibre peak |E| [V/m]', ...
                           'Distance: contact-to-segment distance [mm]'}, ...
        'unit',           {'% activated fibres (axon-diameter weighted)', ...
                           '% fibres with peak |E| >= 200 V/m', ...
                           'V/m (mean per-fibre peak |E|)', ...
                           'mm (minimum Euclidean contact-to-segment distance)'}, ...
        'runtimeHint',    {'~15-20 min per row (OSS-DBS pathway activation modelling; 14-18 min measured)', ...
                           '~1.5 min for the first row of a contact configuration (one OSS-DBS E-field solve, cached), seconds afterwards', ...
                           '~1.5 min for the first row of a contact configuration (one OSS-DBS E-field solve, cached), seconds afterwards', ...
                           'seconds per row (no simulation)'}, ...
        'needsOSS',       {true, true, true, false}, ...
        'takesStimLabel', {true, true, true, false}, ...
        'engine',         {@compute_feature_pam, @compute_feature_vta, ...
                           @compute_feature_efield, @compute_feature_distance});
end

if nargin < 1 || isempty(key)
    fs = REG;
    return
end

key = lower(char(string(key)));
idx = find(strcmp({REG.key}, key), 1);
if isempty(idx)
    error('stimtable_featuresets:unknown', ...
        'Unknown feature set "%s". Valid keys: %s.', key, strjoin({REG.key}, ', '));
end
fs = REG(idx);
end
