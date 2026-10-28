function wPAM = extract_reduced_plic_activations(resultsDir, side, cfgLabel, boundaries)
% EXTRACT_REDUCED_PLIC_ACTIVATIONS  Parse a merged-connectome OSS-DBS pPAM
% run into per-original-tract percent activation, post-hoc, using the
% streamline-ID boundaries recorded when the tracts were merged (see
% CapsPAM's merge_tract_connectome_files.m).
%
% Unlike extract_plic_activations.m (which reads Pathway_status_*.json per
% segment -- only meaningful when each tract is its own OSS-DBS
% "projection"), a merged connectome produces ONE combined projection, so
% there is no per-original-tract Pathway_status JSON. Instead this reads
% the raw per-axon Axon_state_<name>_<side>.mat file directly and splits
% activation by streamline-ID range. This is the same method validated in
% CapsPAM's tract-merging work (exact-match vs. separately-run ground
% truth) -- see project_stimfit_computational_novelties memory.
%
% Inputs
%   resultsDir - <stim>/OSS_sim_files_<side>/Results
%   side       - 'rh' or 'lh'
%   cfgLabel   - the label used when the merged connectome/run was created
%                (Axon_state file is named Axon_state_Combined_<cfgLabel>_<sidefull>.mat)
%   boundaries - struct array from merge_tract_connectome_files.m, in the
%                SAME order the model was trained on (fields: .tract,
%                .startIdx, .endIdx)
%
% Output
%   wPAM - (1 x numel(boundaries)) percent activation, in the SAME order
%          as `boundaries` -- caller (predict_capsule_reduced) must supply
%          boundaries in the exact training column order, not natural
%          segment order.

switch side
    case 'rh', sideFull = 'right';
    case 'lh', sideFull = 'left';
    otherwise, error('extract_reduced_plic_activations:side', 'side must be ''rh'' or ''lh''');
end

axonFile = fullfile(resultsDir, ['Axon_state_Combined_', cfgLabel, '_', sideFull, '.mat']);
assert(isfile(axonFile), 'extract_reduced_plic_activations:missing', 'Missing Axon_state file: %s', axonFile);
a = load(axonFile);

wPAM = nan(1, numel(boundaries));
for i = 1:numel(boundaries)
    b = boundaries(i);
    rows = a.fibers(:,4) >= b.startIdx & a.fibers(:,4) <= b.endIdx;
    streamIDs = unique(a.fibers(rows,4));
    nAct = 0;
    for sidx = streamIDs'
        pts = a.fibers(:,4) == sidx;
        if any(a.fibers(pts,5) == 1)
            nAct = nAct + 1;
        end
    end
    wPAM(i) = 100 * nAct / numel(streamIDs);
end
end
