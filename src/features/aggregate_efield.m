function feat = aggregate_efield(fiber_max, amplitude_mA, reference_mA)
% AGGREGATE_EFIELD  Mean per-fibre peak |E| per segment at the given
% amplitude, from per-fibre peaks solved at reference_mA.
%
%   feat = aggregate_efield(fiber_max, amplitude_mA, reference_mA)
%
%   fiber_max [nSeg x nFib] V/m at reference_mA;  feat [1 x nSeg] V/m.
%
% Provenance: CapsPAM supp_ablation_capture_preds.m,
% fldF(r,:) = mean(v*sc, 2)' with sc = A / REF_MA. Linear mean (the
% log1p variant of the revision diagnostics is NOT part of the paper's
% feature set and is not implemented here).

sc = double(amplitude_mA) / double(reference_mA);
feat = mean(fiber_max * sc, 2)';
end
