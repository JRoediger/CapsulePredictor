function [prob, ciLow, ciUp, wPAM] = run_capsule_pipeline(row, stimLabel, patientDir, options, model)
% RUN_CAPSULE_PIPELINE  End-to-end pipeline for a single StimTable row.
%
% 1. Build S struct for this row (one hemisphere, monopolar).
% 2. Launch headless ea_genvat_butenko (~17 min on Sahin2026).
% 3. Parse Pathway_status JSONs into a Firmin-weighted wPAM (1 x 10).
% 4. Apply trained GLME for postoperative motor SE probability + 95% CI.
%
% Inputs
%   row          - one StimTable row (struct or table row)
%   stimLabel    - per-row label (e.g. 'CapsulePredictor_row_03'); the OSS
%                  output folder will be <patient>/stimulations/native/<stimLabel>/
%   patientDir   - patient root path
%   options      - shared options struct from build_options_for_pam
%   model        - struct loaded from trained_model.mat
%
% Outputs
%   prob, ciLow, ciUp - probability and 95% CI bounds (each scalar)
%   wPAM              - (1 x 10) Firmin-weighted PAM activations

S = build_S_from_row(row, stimLabel, options);

if istable(row)
    side = lower(char(string(row.Hemisphere(1))));
else
    side = lower(char(string(row.Hemisphere)));
end
sideTag = struct('right','rh','left','lh');

runStatus = ea_genvat_butenko(S, options);
expectedIdx = struct('right',1,'left',2);
if ~runStatus(expectedIdx.(side))
    error('run_capsule_pipeline:ossdbs_failed', ...
        'OSS-DBS reported failure for %s side (label=%s)', side, stimLabel);
end

resultsDir = fullfile(patientDir, 'stimulations', 'native', stimLabel, ...
    ['OSS_sim_files_', sideTag.(side)], 'Results');
wPAM = extract_plic_activations(resultsDir, sideTag.(side));

amp = double(row.Amplitude_mA);
[prob, ciLow, ciUp] = predict_capsule(wPAM, amp, model);
end
