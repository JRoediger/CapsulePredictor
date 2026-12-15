function feat = aggregate_logfield(fiber_max, amplitude_mA, reference_mA)
% AGGREGATE_LOGFIELD  Mean per-fibre log(1 + peak |E|) per segment at the given amplitude,
% from per-fibre peaks solved at reference_mA.
%
%   feat = aggregate_logfield(fiber_max, amplitude_mA, reference_mA)
%
%   fiber_max [nSeg x nFib] V/m at reference_mA;  feat [1 x nSeg] log(1 + V/m).
%
% Provenance: CapsPAM scripts/homogeneous/route2_postop_only_efield_vta.m ("LOGFIELD"),
% feat = mean(log1p(fiber_max * A / REF_MA), 2)'. The log compresses the near-contact tail
% of the field distribution before averaging (revision diagnostics, 2026-10). Used by the
% logfield_* models only; the published efield model is the linear mean (aggregate_efield).
sc = double(amplitude_mA) / double(reference_mA);
feat = mean(log1p(fiber_max * sc), 2)';
end
