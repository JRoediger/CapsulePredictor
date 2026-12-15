function [feat, info] = compute_feature_fastfield(row, stimLabel, patientDir, ctx, family)
% COMPUTE_FEATURE_FASTFIELD  Ten-segment field feature in the FASTFIELD representation:
% per-fibre peak fields superposed from the patient's StimFit E-field library
% (fastfield_reference_fiber_max), aggregated per segment at the row amplitude.
%
%   feat = compute_feature_fastfield(row, stimLabel, patientDir, ctx, family)
%
%   family  'vta'      percent of fibres with peak |E| >= 200 V/m        (aggregate_vta)
%           'efield'   mean per-fibre peak |E| [V/m]                      (aggregate_efield)
%           'logfield' mean log(1 + peak |E|)                              (aggregate_logfield)
%
% feat (1 x 10), NATURAL order Seg_I..Seg_X. No OSS-DBS run: stimLabel is recorded only.
% Used by the registry entries with representation 'fastfield' (stimtable_featuresets); the
% StimFit API (capsule_prob) runs the same superposition and aggregation.
[fm, info] = fastfield_reference_fiber_max(row, patientDir, ctx);
A = double(row.Amplitude_mA(1));
feat = aggregate_feature(fm, A, info.reference_mA, family);
if strcmpi(family, 'vta'), info.threshold_Vm = 200; end
info.stimLabel = stimLabel; info.amplitude_mA = A; info.family = lower(char(string(family)));
end
