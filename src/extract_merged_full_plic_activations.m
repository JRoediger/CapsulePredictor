function [wPAM, perDiamPAM] = extract_merged_full_plic_activations(resultsDir, side, cfgLabel, boundaries, diameters)
% EXTRACT_MERGED_FULL_PLIC_ACTIVATIONS  Parse a merged-connectome, full
% 9-diameter-sweep OSS-DBS pPAM run into Firmin-weighted per-segment percent
% activation, matching extract_plic_activations.m's output shape/semantics
% but sourced from ONE merged connectome file's per-diameter-sample
% Axon_state output instead of 10 separate tracts' Pathway_status JSONs.
%
% For each of the `numel(diameters)` diameter samples, reads
% Axon_state_Combined_<cfgLabel>_<sidefull>_<sample>.mat (raw per-axon
% activation) and splits activation by streamline-ID range (same validated
% method as extract_reduced_plic_activations.m), giving a
% (nDiam x nSeg) matrix, then Firmin-weights across diameters exactly like
% extract_plic_activations.m does.
%
% NOTE: unlike extract_plic_activations.m's damaged-correction (percent_activated
% / (0.01*(100-percent_damaged)), read from each segment's own Pathway_status
% JSON), this uses the raw activated/total-streamlines-in-file ratio per
% tract, same as extract_reduced_plic_activations.m -- validated as
% equivalent for the reduced (single-diameter) case earlier this session
% (exact-match vs. separately-run ground truth). Not yet independently
% re-confirmed for the 9-diameter-sweep case -- see the caller
% (build_options_for_pam_merged_full.m's validation script) for the
% cross-check against a separate/unmerged full-model run.
%
% Inputs
%   resultsDir - <stim>/OSS_sim_files_<side>/Results
%   side       - 'rh' or 'lh'
%   cfgLabel   - label used when the merged connectome was created (here: 'full_merged')
%   boundaries - struct array from merge_tract_connectome_files.m, in
%                NATURAL segment order [I,II,...,X] (matches
%                build_options_for_pam_merged_full.m's SEG_ROMAN_LIST)
%   diameters  - (1 x nDiam) simulated axon diameters, e.g. 2:10
%
% Outputs
%   wPAM       - (1 x 10) Firmin-weighted percent activation, natural
%                segment order Seg_I->wPAM(1),...,Seg_X->wPAM(10) -- SAME
%                convention as extract_plic_activations.m, so this can be
%                fed directly into the EXISTING predict_capsule.m unchanged.
%   perDiamPAM - (nDiam x 10) raw per-sample, per-segment activation (diagnostics)

switch side
    case 'rh', sideFull = 'right';
    case 'lh', sideFull = 'left';
    otherwise, error('extract_merged_full_plic_activations:side', 'side must be ''rh'' or ''lh''');
end

nDiam = numel(diameters);
nSeg  = numel(boundaries);
perDiamPAM = nan(nDiam, nSeg);

for sample_i = 1:nDiam
    axonFile = fullfile(resultsDir, sprintf('Axon_state_Combined_%s_%s_%d.mat', cfgLabel, sideFull, sample_i));
    assert(isfile(axonFile), 'extract_merged_full_plic_activations:missing', ...
        'Missing Axon_state file: %s', axonFile);
    a = load(axonFile);

    for k = 1:nSeg
        b = boundaries(k);
        rows = a.fibers(:,4) >= b.startIdx & a.fibers(:,4) <= b.endIdx;
        streamIDs = unique(a.fibers(rows,4));
        nAct = 0;
        for sidx = streamIDs'
            pts = a.fibers(:,4) == sidx;
            if any(a.fibers(pts,5) == 1)
                nAct = nAct + 1;
            end
        end
        perDiamPAM(sample_i, k) = 100 * nAct / numel(streamIDs);
    end
end

wPAM = apply_diameter_weighting(perDiamPAM, diameters);
end
