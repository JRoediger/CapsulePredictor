function [feat, info] = compute_feature_efield(row, stimLabel, patientDir, ctx)
% COMPUTE_FEATURE_EFIELD  Ten-segment electric-field feature: mean over the
% 100 fibres of each PLIC segment of the per-fibre peak field magnitude at
% the row amplitude [V/m].
%
%   feat = compute_feature_efield(row, stimLabel, patientDir, ctx)
%
% feat (1 x 10), NATURAL order Seg_I..Seg_X, V/m. The E-field solve is
% shared with compute_feature_vta (efield_reference_fiber_max.m).
%
% Provenance: CapsPAM scripts/supp_ablation_capture_preds.m, line
% fldF(r,:) = mean(v*sc, 2)' with sc = A / 1.0 mA (linear mean, no log).

[fm, info] = efield_reference_fiber_max(row, patientDir, ctx);
A = double(row.Amplitude_mA(1));
feat = aggregate_efield(fm, A, info.reference_mA);
info.stimLabel = stimLabel; info.amplitude_mA = A;
end
