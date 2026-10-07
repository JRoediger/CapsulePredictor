function [prob, ciLow, ciUp, wPAM] = run_capsule_pipeline(row, stimLabel, patientDir, options, model, verbose)
% RUN_CAPSULE_PIPELINE  End-to-end pipeline for a single StimTable row.
%
% 1. Build S struct for this row (one hemisphere, monopolar).
% 2. Launch headless ea_genvat_butenko (full model: ~17 min on Sahin2026;
%    reduced 3-tract merged model: ~1.2 min, see
%    project_reduced_tract_model_publication memory).
% 3. Parse OSS-DBS output into wPAM: Firmin-weighted per-segment (1 x 10)
%    for the full model (natural or merged connectome), or a post-hoc
%    merged-tract split (1 x 3) for the reduced model -- branches on which
%    options builder produced `options`:
%      build_options_for_pam.m           -> extract_plic_activations.m
%      build_options_for_pam_merged_full.m (options.mergedBoundaries)
%                                         -> extract_merged_full_plic_activations.m
%      build_options_for_pam_reduced.m   (options.reducedBoundaries)
%                                         -> extract_reduced_plic_activations.m
% 4. Apply the matching trained GLME for postoperative motor SE
%    probability + 95% CI: predict_capsule.m (full, either connectome
%    variant -- both produce the same 1x10 natural-segment-order wPAM) or
%    predict_capsule_reduced.m (reduced only).
%
% Inputs
%   row          - one StimTable row (struct or table row)
%   stimLabel    - per-row label (e.g. 'CapsulePredictor_row_03'); the OSS
%                  output folder will be <patient>/stimulations/native/<stimLabel>/
%   patientDir   - patient root path
%   options      - shared options struct from build_options_for_pam,
%                  build_options_for_pam_merged_full, or build_options_for_pam_reduced
%   model        - struct loaded from trained_model.mat (full -- use for
%                  BOTH the natural and merged-full connectome variants) or
%                  trained_model_reduced_diam4_IVVII.mat (reduced) --
%                  must match whichever `options` builder was used.
%   verbose      - true to let OSS-DBS / Lead-DBS log to the Command Window
%                  during the long pPAM step; false (default) wraps that
%                  single call in evalc so only this function's structured
%                  4-step progress is shown, and writes what it captured to
%                  <patient>/stimulations/native/<stimLabel>/capsule_pipeline.log.
%
% Outputs
%   prob, ciLow, ciUp - probability and 95% CI bounds (each scalar)
%   wPAM              - (1 x 10) Firmin-weighted PAM activations (full) or
%                        (1 x 3) merged-split activations (reduced)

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
% Shadow the live, shared Lead-DBS install with a pinned worktree for the
% duration of this call -- see ensure_stimfit_leaddbs_worktree.m for why.
leaddbsPathGuard = scoped_leaddbs_worktree_path(); %#ok<NASGU>
logPath = '';
if verbose
    runStatus = ea_genvat_butenko(S, options);
else
    [ossText, runStatus] = evalc('ea_genvat_butenko(S, options)');
    % Keep what OSS-DBS printed beside the call's own results, so a failed
    % or doubtful run can be read afterwards.
    logPath = fullfile(patientDir, 'stimulations', 'native', stimLabel, 'capsule_pipeline.log');
    fid = fopen(logPath, 'w');
    if fid >= 0
        fwrite(fid, ossText);
        fclose(fid);
    else
        logPath = '';
    end
end
clear leaddbsPathGuard  % restore the live Lead-DBS path immediately after the call
if isempty(logPath)
    fprintf('         OSS-DBS done in %.1f min.\n', toc(t0)/60);
else
    fprintf('         OSS-DBS done in %.1f min (its output: %s).\n', toc(t0)/60, logPath);
end

if ~runStatus(expectedIdx.(side))
    error('run_capsule_pipeline:ossdbs_failed', ...
        'OSS-DBS reported failure for %s side (label=%s)', side, stimLabel);
end

isReduced    = isfield(options, 'reducedBoundaries');
isMergedFull = isfield(options, 'mergedBoundaries');
resultsDir = fullfile(patientDir, 'stimulations', 'native', stimLabel, ...
    ['OSS_sim_files_', sideTag.(side)], 'Results');

if isReduced
    fprintf('   [3/4] Extracting merged-tract activations from OSS-DBS output (reduced model)...\n');
    wPAM = extract_reduced_plic_activations(resultsDir, sideTag.(side), options.reducedCfgLabel, options.reducedBoundaries);
elseif isMergedFull
    fprintf('   [3/4] Extracting merged-tract activations from OSS-DBS output (full model, merged connectome)...\n');
    wPAM = extract_merged_full_plic_activations(resultsDir, sideTag.(side), options.mergedCfgLabel, options.mergedBoundaries, 2:10);
else
    fprintf('   [3/4] Extracting PLIC segment activations from OSS-DBS JSONs...\n');
    wPAM = extract_plic_activations(resultsDir, sideTag.(side));
end

fprintf('   [4/4] Computing GLME prediction + 95%% CI...\n');
amp = double(row.Amplitude_mA);
if isReduced
    [prob, ciLow, ciUp] = predict_capsule_reduced(wPAM, amp, model);
else
    [prob, ciLow, ciUp] = predict_capsule(wPAM, amp, model);
end
end
