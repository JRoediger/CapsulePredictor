function feat = aggregate_feature(fiber_max, amplitude_mA, reference_mA, family)
% AGGREGATE_FEATURE  Ten-segment feature of a field feature family from per-fibre peaks.
%
%   feat = aggregate_feature(fiber_max, amplitude_mA, reference_mA, family)
%
%   family  'vta'      percent of fibres with peak |E| >= 200 V/m   (aggregate_vta)
%           'efield'   mean per-fibre peak |E| [V/m]                 (aggregate_efield)
%           'logfield' mean log(1 + peak |E|)                         (aggregate_logfield)
%
% One dispatch shared by the GUI engine (compute_feature_fastfield) and the StimFit API
% (capsule_prob), so both aggregate identically.
switch lower(char(string(family)))
    case 'vta',      feat = aggregate_vta(fiber_max, amplitude_mA, reference_mA, 200);
    case 'efield',   feat = aggregate_efield(fiber_max, amplitude_mA, reference_mA);
    case 'logfield', feat = aggregate_logfield(fiber_max, amplitude_mA, reference_mA);
    otherwise, error('aggregate_feature:family', 'Unknown feature family "%s".', family);
end
end
