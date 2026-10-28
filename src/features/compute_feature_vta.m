function [feat, info] = compute_feature_vta(row, stimLabel, patientDir, ctx)
% COMPUTE_FEATURE_VTA  Ten-segment VTA feature: percent of fibres per PLIC
% segment whose peak field magnitude at the row amplitude is >= 200 V/m.
%
%   feat = compute_feature_vta(row, stimLabel, patientDir, ctx)
%
% feat (1 x 10), NATURAL order Seg_I..Seg_X, percent. stimLabel is accepted
% for interface parity; the E-field solve is keyed by contact configuration
% (see efield_reference_fiber_max.m) and shared with compute_feature_efield.
%
% Provenance: CapsPAM src/mapping/vta_segment_pct.m and
% scripts/supp_ablation_capture_preds.m (VTA_THRESH = 200 V/m, REF_MA = 1.0).

[fm, info] = efield_reference_fiber_max(row, patientDir, ctx);
A = double(row.Amplitude_mA(1));
feat = aggregate_vta(fm, A, info.reference_mA, 200);
info.stimLabel = stimLabel; info.threshold_Vm = 200; info.amplitude_mA = A;
end
