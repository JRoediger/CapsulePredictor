function [wPAM, segmentNames, perDiamPAM, dropped] = extract_plic_activations_merged(stimDir, side, connName, boundaries, nDiam)
% EXTRACT_PLIC_ACTIVATIONS_MERGED  Per-segment Firmin-weighted PAM from ONE merged PLIC run.
%
%   [wPAM, segmentNames, perDiamPAM, dropped] = ...
%       extract_plic_activations_merged(stimDir, side, connName, boundaries, nDiam)
%
% The merged run feeds OSS-DBS a single pathway per hemisphere that contains all ten
% PLIC segments (create_merged_tract_connectome.m), so each diameter sample needs one
% NEURON pass instead of ten. This function restores the per-segment view and returns
% exactly what extract_plic_activations.m returns for the ten-file run:
%
%   wPAM         (1 x 10) Firmin-weighted percent activation, natural order Seg_I..Seg_X
%   segmentNames {1 x 10}
%   perDiamPAM   (nDiam x 10) survived-activation per diameter sample and segment
%   dropped      (1 x 10) logical, segments without a surviving fibre (0 %, as in training)
%
% Inputs
%   stimDir    - <patientDir>/stimulations/native/<stimLabel>
%   side       - 'rh' or 'lh'
%   connName   - merged connectome name (options.mergedConnName)
%   boundaries - struct array from merge_tract_connectome_files.m in natural order:
%                .tract, .startIdx, .endIdx = ORIGINAL streamline-id range of each segment
%   nDiam      - number of diameter samples (9)
%
% How the segment of every simulated axon is recovered
%   Lead-DBS (ea_prepare_fibers.m) pre-filters the merged pathway with its Kuncel sphere and
%   length filter, renumbers the surviving streamlines 1..N in column 4 and keeps the ORIGINAL
%   id in column 5, then saves the result as <stimDir>/<connName>/data1.mat (right) or
%   data2.mat (left), field <tractName>. OSS-DBS's Axon_state_<tractName>_<sample>.mat carries
%   the renumbered id (column 4) and the per-compartment status (column 5: 1 activated,
%   -1 damaged, -2 CSF, 0 not activated). Joining the two on the renumbered id gives the
%   original id, and the boundaries give the segment.
%
% Percentages follow OSS-DBS's Pathway_status convention per segment: activated and damaged
% are counted over the streamlines that survived the Lead-DBS pre-filter, and the survived
% correction percent_activated / (0.01 * (100 - percent_damaged)) is applied as in
% extract_plic_activations.m and the training capture.

switch side
    case 'rh', sideFull = 'right'; dataFile = 'data1.mat';
    case 'lh', sideFull = 'left';  dataFile = 'data2.mat';
    otherwise, error('extract_plic_activations_merged:side', 'side must be ''rh'' or ''lh''');
end
nSeg = numel(boundaries);
romans = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};
segmentNames = strcat({'Seg_'}, romans(1:nSeg));
tractName = sprintf('Combined_%s_%s', regexprep(connName, '^PLIC_Sahin2026_merged_', ''), sideFull);
resultsDir = fullfile(stimDir, ['OSS_sim_files_', side], 'Results');

% renumbered id -> original id (Lead-DBS filtered copy of the merged pathway)
f = fullfile(stimDir, connName, dataFile);
assert(isfile(f), 'extract_plic_activations_merged:noFilteredFibers', 'Filtered fibre file not found: %s', f);
D = load(f);
assert(isfield(D, tractName), 'extract_plic_activations_merged:noTract', 'Field %s missing in %s', tractName, f);
fb = D.(tractName).fibers;                              % [x y z newIdx origIdx]
[newIds, first] = unique(fb(:, 4), 'stable');
origIds = fb(first, 5);
origOfNew = containers.Map(num2cell(newIds), num2cell(origIds));
segOfOrig = zeros(max([boundaries.endIdx]), 1);
for k = 1:nSeg, segOfOrig(boundaries(k).startIdx:boundaries(k).endIdx) = k; end

perDiamPAM = zeros(nDiam, nSeg);
nStream = zeros(1, nSeg);
for sample_i = 1:nDiam
    a = load(fullfile(resultsDir, sprintf('Axon_state_%s_%d.mat', tractName, sample_i)));
    ids = unique(a.fibers(:, 4));
    nAct = zeros(1, nSeg); nDam = zeros(1, nSeg); n = zeros(1, nSeg);
    for id = ids'
        st = a.fibers(a.fibers(:, 4) == id, 5);
        assert(isKey(origOfNew, id), 'extract_plic_activations_merged:unmapped', 'Axon id %d has no entry in %s', id, f);
        k = segOfOrig(origOfNew(id));
        n(k) = n(k) + 1;
        if any(st == 1),       nAct(k) = nAct(k) + 1;
        elseif any(st == -1),  nDam(k) = nDam(k) + 1;
        end
    end
    nStream = max(nStream, n);
    for k = 1:nSeg
        if n(k) == 0, perDiamPAM(sample_i, k) = 0; continue; end
        pa = 100 * nAct(k) / n(k); pd = 100 * nDam(k) / n(k);
        if 100 - pd <= 0
            perDiamPAM(sample_i, k) = 0;
        else
            perDiamPAM(sample_i, k) = max(0, min(100, pa / (0.01 * (100 - pd))));
        end
    end
end
dropped = nStream == 0;
wPAM = apply_diameter_weighting(perDiamPAM, 2:10);
end
