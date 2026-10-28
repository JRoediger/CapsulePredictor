function monrev_se = build_monrev_stimsets_batch(patientfolder, side, pam_options, boundaries, cfgLabel, model, amplitudes, nconts, runner)
% BUILD_MONREV_STIMSETS_BATCH  Batch-compute the full monopolar-review
% side-effect probability grid (nconts x nampl) for one side, using ONE
% ea_genvat_butenko StimSets call PER CONTACT (nconts calls/side total)
% instead of nconts*nampl fully separate live calls.
%
% IMPORTANT (2026-08-05): earlier version of this function combined ALL
% contacts into a single CSV/call ("Option A"). That is WRONG and was
% found to reproduce the full pre-fix discrepancy at production scale --
% Konstantin Butenko's axon-centering fix (OSS-DBS commit ecd217b7,
% "ignore 0 mA contacts when seeding axons") only excludes contacts that
% are NEVER nonzero anywhere in the submitted batch; any contact used in
% at least one row counts as globally "active" for EVERY protocol's
% centering in that same call, not just its own row (confirmed by reading
% axon_models.py directly: `ampl_vector` is contact-indexed, accumulated
% across all protocols with no per-row reset). A batch spanning all
% nconts contacts (as any real monopolar review must) therefore puts
% every contact in `centering_coordinates` regardless of fix, reproducing
% the original bug. Small-scale validation only ever had 1-3 contacts
% globally active across its whole batch, which is why it looked clean --
% see project_stimsets_pam_speedup memory for the full investigation,
% including a confirmatory test showing even a single geometrically-distant
% extra active contact (not just "many" contacts) reintroduces significant
% error.
%
% This version isolates each contact into its OWN CSV/call (one row per
% amplitude, only that one contact ever nonzero anywhere in that call's
% batch) so `centering_coordinates` is correctly scoped to just that one
% contact every time -- matching the validated single-contact scenario
% exactly, regardless of how many total contacts the electrode has.
%
% Only supports the reduced model (options.PAMreduced) for now, matching
% this feature's original scoping decision (see project_stimfit_computational_novelties
% memory) -- the full model's per-call cost is dominated by the 9-diameter
% Firmin sweep, not per-setting FEM solves, so batching helps far less there.
%
% Inputs
%   patientfolder - Lead-DBS BIDS subject derivative folder
%   side          - 1 (right) or 2 (left), StimFit's sidename convention
%   pam_options   - from build_options_for_pam_reduced.m (a copy is
%                   modified locally with stimSetMode=1; caller's struct
%                   is untouched since MATLAB passes by value)
%   boundaries    - from build_options_for_pam_reduced.m (training column
%                   order [VII, V, I])
%   cfgLabel      - from build_options_for_pam_reduced.m
%   model         - trained_model_reduced_diam4_IVVII.mat contents
%   amplitudes    - (1 x nampl) mA values, options.ampl
%   nconts        - number of contacts on the electrode
%   runner        - optional @(label, fn) that runs fn(), one ea_genvat_butenko
%                   call, and may capture what it prints; default: fn() as is
%                   (live output). StimFit passes one that appends the call's
%                   output to a log beside monrev.mat (sf.io.runLogged).
%
% Output
%   monrev_se - (nconts x nampl) side-effect probability, same convention
%               as stimfit_main.m's monrev_se(:,:,side).

if exist('scoped_leaddbs_worktree_path', 'file') ~= 2
    addpath('D:\StimFit_v2\Helpers');
end

if nargin < 9 || isempty(runner)
    runner = @(label, fn) fn();
end

nampl = numel(amplitudes);
pam_options.stimSetMode = 1;

sideStr  = {'right','left'};
sideCode = {'rh','lh'};

monrev_se = nan(nconts, nampl);

for ci = 1:nconts
    row = struct();
    row.Hemisphere    = sideStr{side};
    row.Amplitude_mA  = 2.5;   % structural only -- real per-protocol currents come from the CSV
    row.PulseWidth_us = 60;
    row.IPG           = 100;
    for k = 1:nconts
        row.(sprintf('c%d', k)) = 0;
    end
    row.(sprintf('c%d', ci)) = -100;   % structural only, ensures S has this contact active

    stimLabel = sprintf('MonrevStimSetsBatch_%s_c%d', sideStr{side}, ci);
    S = build_S_from_row(row, stimLabel, pam_options);

    stimFolder = fullfile(patientfolder, 'stimulations', 'native', stimLabel);
    if ~isfolder(stimFolder), mkdir(stimFolder); end

    % Protocol matrix: one row per amplitude, ONLY contact ci ever nonzero
    % anywhere in this CSV -- keeps centering_coordinates scoped to just
    % this one contact (see function header).
    protocolsMA = zeros(nampl, nconts);
    protocolsMA(:, ci) = -amplitudes(:);

    T = array2table(protocolsMA);
    for c = 1:nconts
        T.Properties.VariableNames(c) = {['Contact_', num2str(c-1)]};
    end
    % ea_genvat_butenko.m (StimSets branch) expects a side-numbered
    % filename -- Current_protocols_<N>.csv where N is OSS-DBS's own
    % 0-indexed hemisphere code (0=right, 1=left), NOT related to how many
    % protocols/contacts we have. StimFit's `side` here is 1=right,2=left,
    % so N = side-1. Getting this wrong silently misapplies the CSV to the
    % wrong hemisphere's geometry (right happens to match side-1=0 by
    % coincidence, which is why every earlier right-only validation test
    % looked correct) -- see project_stimsets_pam_speedup memory.
    ossdbsSideNum = side - 1;
    csvPath = fullfile(stimFolder, sprintf('Current_protocols_%d.csv', ossdbsSideNum));
    writetable(T, csvPath);

    leaddbsPathGuard = scoped_leaddbs_worktree_path(); %#ok<NASGU>
    runner(sprintf('OSS-DBS %s (contact %d/%d)', stimLabel, ci, nconts), @() ea_genvat_butenko(S, pam_options));
    clear leaddbsPathGuard

    resultsDir = fullfile(stimFolder, ['OSS_sim_files_', sideCode{side}], 'Results');
    wPAM_all = extract_stimsets_batch_activations(resultsDir, sideCode{side}, cfgLabel, boundaries, nampl);

    for ai = 1:nampl
        monrev_se(ci, ai) = predict_capsule_reduced(wPAM_all(ai, :), amplitudes(ai), model);
    end
end
end
