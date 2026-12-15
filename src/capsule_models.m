function T = capsule_models()
% CAPSULE_MODELS  The models StimFit can use as its side-effect constraint (capsule_load / capsule_prob).
%
%   T = capsule_models()
%
% T: struct array, one entry per model, with key (registry key, the value StimFit's
% sideeffect.model takes), family, label, unit, conductor, cohort and default (true for the one
% model StimFit uses unless told otherwise). These are the registry entries in the fastfield
% representation (stimtable_featuresets): postop-only models trained on per-fibre peak fields
% superposed from the patient's StimFit E-field library, so they need no simulation of their own.
% The published models of release 0.2.0 are not offered: they were trained on a different field
% representation (docs/VALIDATION.md) and need an OSS-DBS solve per setting.
% Default efield_postop since the retraining on library features (model version 0.4-dev,
% 2026-12-15): highest leave-one-patient-out COD of the three (34.1 %); logfield_postop until then.
DEFAULT = 'efield_postop';
R = stimtable_featuresets();
R = R(strcmp({R.representation}, 'fastfield'));
T = struct('key', {R.key}, 'family', {R.family}, 'label', {R.label}, 'unit', {R.unit}, ...
    'conductor', {R.conductor}, 'cohort', {R.cohort}, 'default', num2cell(strcmp({R.key}, DEFAULT)));
end
