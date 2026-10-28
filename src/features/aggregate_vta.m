function feat = aggregate_vta(fiber_max, amplitude_mA, reference_mA, threshold_Vm)
% AGGREGATE_VTA  Percent of fibres per segment with peak |E| >= threshold at
% the given amplitude, from per-fibre peaks solved at reference_mA.
%
%   feat = aggregate_vta(fiber_max, amplitude_mA, reference_mA, threshold_Vm)
%
%   fiber_max  [nSeg x nFib] V/m at reference_mA;  feat [1 x nSeg] percent.
%   Linear scaling: field at A = fiber_max * A / reference_mA.
%
% Provenance: CapsPAM vta_segment_pct.m (threshold at reference current
% = threshold_Vm * reference_mA / A) and supp_ablation_capture_preds.m
% (100*mean(v*sc >= VTA_THRESH, 2)). Both forms are the same comparison.

sc = double(amplitude_mA) / double(reference_mA);
feat = 100 * mean(fiber_max * sc >= threshold_Vm, 2)';
end
