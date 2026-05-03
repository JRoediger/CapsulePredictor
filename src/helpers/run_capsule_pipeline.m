function [prob, ciLow, ciUp, wPAM] = run_capsule_pipeline(row, stimLabel, patientDir, options, model, verbose)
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
%   verbose      - true to let OSS-DBS / Lead-DBS log to the Command Window
%                  during the long pPAM step; false (default) wraps that
%                  single call in evalc so only this function's structured
%                  4-step progress is shown.
%
% Outputs
%   prob, ciLow, ciUp - probability and 95% CI bounds (each scalar)
%   wPAM              - (1 x 10) Firmin-weighted PAM activations

if nargin < 6 || isempty(verbose)
    verbose = false;
end

if istable(row)
    side = lower(char(string(row.Hemisphere(1))));
else
    side = lower(char(string(row.Hemisphere)));
end
sideTag = struct('right','rh','left','lh');
expectedIdx = struct('right',1,'left',2);

fprintf('   [1/4] Building stimulation parameter struct...\n');
S = build_S_from_row(row, stimLabel, options);

fprintf('   [2/4] Running OSS-DBS pPAM (10-20 min, no per-step output without Verbose)...\n');
t0 = tic;
if verbose
    runStatus = ea_genvat_butenko(S, options);
else
    [~, runStatus] = evalc('ea_genvat_butenko(S, options)');
end
fprintf('         OSS-DBS done in %.1f min.\n', toc(t0)/60);

if ~runStatus(expectedIdx.(side))
    error('run_capsule_pipeline:ossdbs_failed', ...
        'OSS-DBS reported failure for %s side (label=%s)', side, stimLabel);
end

fprintf('   [3/4] Extracting PLIC segment activations from OSS-DBS JSONs...\n');
resultsDir = fullfile(patientDir, 'stimulations', 'native', stimLabel, ...
    ['OSS_sim_files_', sideTag.(side)], 'Results');
wPAM = extract_plic_activations(resultsDir, sideTag.(side));

fprintf('   [4/4] Computing GLME prediction + 95%% CI...\n');
amp = double(row.Amplitude_mA);
[prob, ciLow, ciUp] = predict_capsule(wPAM, amp, model);
end
