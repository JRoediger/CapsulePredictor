function [wPAM, segmentNames, perDiamPAM, dropped] = extract_plic_activations(resultsDir, side)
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
%   dropped      - (1 x 10) logical, true for segments that OSS-DBS did not
%                  simulate (see below); their activation is 0.
%
% Segments without result files: Lead-DBS pre-filters the connectome with a
% spherical ROI around the active contact (ea_prepare_fibers ->
% ea_filterfiber_stim, Kuncel 2008 radius x 3, i.e. ~6 mm at 1 mA) before
% OSS-DBS runs. A segment with no fibre inside that sphere is not passed to
% OSS-DBS at all (no "Total axons in <segment>" line in Results/ossdbs.log,
% no Pathway_status JSON). The training capture script (PAM_over_diams.m)
% recorded such segments as 0 % activation and the cohort tables carry those
% zeros, so the same rule is applied here. A missing JSON for a segment that
% OSS-DBS DID simulate (listed in ossdbs.log, or some of its samples present)
% is still an error.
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
dropped    = false(1, nSeg);
simulated  = local_simulated_pathways(resultsDir);   % from ossdbs.log; {} if no log

for k = 1:nSeg
    pathway = sprintf('Seg_%s_%s', romans{k}, sideTag);
    files = arrayfun(@(i) fullfile(resultsDir, sprintf('Pathway_status_%s_%d.json', pathway, i)), 1:nDiam, 'UniformOutput', false);
    present = cellfun(@isfile, files);
    if ~any(present) && ~any(strcmp(simulated, pathway))
        % not passed to OSS-DBS (outside the Lead-DBS pre-filter sphere): 0 %, as in training
        perDiamPAM(:, k) = 0;
        dropped(k) = true;
        continue
    end
    for sample_i = 1:nDiam
        f = files{sample_i};
        if ~present(sample_i)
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


function names = local_simulated_pathways(resultsDir)
% Pathways OSS-DBS reported seeding ("Total axons in <name>: N" in ossdbs.log).
names = {};
logFile = fullfile(resultsDir, 'ossdbs.log');
if ~isfile(logFile), return; end
txt = fileread(logFile);
tok = regexp(txt, 'Total axons in (\S+):', 'tokens');
names = unique(cellfun(@(c) c{1}, tok, 'UniformOutput', false));
end
