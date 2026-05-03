function [wPAM, segmentNames, perDiamPAM] = extract_plic_activations(resultsDir, side)
% EXTRACT_PLIC_ACTIVATIONS  Parse OSS-DBS pPAM JSONs into a Firmin-weighted PAM row.
%
% Reads the 9 fiber-diameter samples x 10 PLIC segments produced by a
% probabilistic-PAM run with PLIC_Sahin2026 and 'damaged' intersection
% policy, recomputes 'survived' activation, then collapses across diameters
% using the human CST diameter histogram.
%
% Inputs
%   resultsDir - <stim>/OSS_sim_files_<side>/Results
%   side       - 'rh' or 'lh'
%
% Outputs
%   wPAM         - (1 x 10) Firmin-weighted percent activation, ordered by
%                  Roman-numeral segment index in the connectome:
%                  Seg_I -> wPAM(1), Seg_II -> wPAM(2), ..., Seg_X -> wPAM(10).
%                  Note: this is the natural segment order, NOT the trained
%                  model's CSTd basis order. The trained model uses the
%                  reverse mapping (Seg_I = CSTd_10, ..., Seg_X = CSTd_1);
%                  predict_capsule.m takes wPAM in segment order and flips
%                  internally before applying the PCA basis.
%   segmentNames - {1 x 10} cell, {'Seg_I','Seg_II',...,'Seg_X'}
%   perDiamPAM   - (9 x 10) raw survived-activation per diameter sample x
%                  segment, in the same column order (for diagnostics).
%
% The 'damaged' correction:
%   percent_activated_survived = percent_activated / (0.01 * (100 - percent_damaged))
% mirrors PAM_over_diams.m line 77 and the Firmin/Roediger 2026 training pipeline.

assert(isfolder(resultsDir), 'Results folder not found: %s', resultsDir);
assert(any(strcmp(side, {'rh', 'lh'})), 'side must be ''rh'' or ''lh''');

switch side
    case 'rh', sideTag = 'right';
    case 'lh', sideTag = 'left';
end

nDiam = 9;        % training-time pPAM uses 9 fiber diameters (2..10 um equidistant)
nSeg  = 10;       % PLIC has 10 segments per side

romans = {'I','II','III','IV','V','VI','VII','VIII','IX','X'};
segmentNames = strcat({'Seg_'}, romans);

perDiamPAM = nan(nDiam, nSeg);

for k = 1:nSeg
    pathway = sprintf('Seg_%s_%s', romans{k}, sideTag);
    for sample_i = 1:nDiam
        f = fullfile(resultsDir, sprintf('Pathway_status_%s_%d.json', pathway, sample_i));
        if ~isfile(f)
            error('extract_plic_activations:missing', ...
                'Missing JSON: %s', f);
        end
        j = jsondecode(fileread(f));
        survived_denom = 100 - j.percent_damaged;
        if survived_denom <= 0
            % All axons damaged -> no surviving subset. Treat as 0% activation.
            perDiamPAM(sample_i, k) = 0;
        else
            v = j.percent_activated / (0.01 * survived_denom);
            v = max(0, min(100, v));
            perDiamPAM(sample_i, k) = v;
        end
    end
end

wPAM = apply_diameter_weighting(perDiamPAM, 2:10);
end
