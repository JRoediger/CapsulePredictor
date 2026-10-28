function wPAM_all = extract_stimsets_batch_activations(resultsDir, sideCode, cfgLabel, boundaries, nProtocols)
% EXTRACT_STIMSETS_BATCH_ACTIVATIONS  Parse a multi-protocol StimSets batch
% run into per-original-tract percent activation, one row per protocol.
%
% Mirrors extract_reduced_plic_activations.m's per-tract boundary-split
% method (same merged-connectome Axon_state format), but loops over
% StimSets PROTOCOLS (0-indexed suffix on the Axon_state filename) instead
% of a single call's one Axon_state file. Naming confirmed empirically
% (2026-08-05, test_stimsets_batch_small.m runs):
% Axon_state_Combined_<cfgLabel>_<sideFull>_<protocolIndex>.mat.
%
% Inputs
%   resultsDir  - <stim>/OSS_sim_files_<sideCode>/Results
%   sideCode    - 'rh' or 'lh'
%   cfgLabel    - as used to build the merged connectome
%   boundaries  - struct array, training column order (see
%                 build_options_for_pam_reduced.m)
%   nProtocols  - number of StimSets protocols submitted in this batch
%
% Output
%   wPAM_all - (nProtocols x numel(boundaries)) percent activation, row p
%              corresponds to protocol index (p-1) in the submitted CSV.

switch sideCode
    case 'rh', sideFull = 'right';
    case 'lh', sideFull = 'left';
    otherwise, error('extract_stimsets_batch_activations:side', 'sideCode must be ''rh'' or ''lh''');
end

wPAM_all = nan(nProtocols, numel(boundaries));
for p = 0:nProtocols-1
    axonFile = fullfile(resultsDir, sprintf('Axon_state_Combined_%s_%s_%d.mat', cfgLabel, sideFull, p));
    assert(isfile(axonFile), 'extract_stimsets_batch_activations:missing', 'Missing Axon_state file: %s', axonFile);
    a = load(axonFile);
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
        wPAM_all(p+1, i) = 100 * nAct / numel(streamIDs);
    end
end
end
