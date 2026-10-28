function [feat, info] = compute_feature_pam(row, stimLabel, patientDir, ctx)
% COMPUTE_FEATURE_PAM  Ten-segment pathway activation (primary feature set).
%
%   feat = compute_feature_pam(row, stimLabel, patientDir, ctx)
%
% Runs OSS-DBS probabilistic PAM headlessly (ea_genvat_butenko with the
% training-time options in ctx.options: McNeal1976 axons, 'damaged'
% intersection, 9 diameters 2..10 um, PLIC_Sahin2026, SPM + Cole-Cole 4),
% then collapses the per-diameter activations with the Firmin 2014
% histogram.
%
% Returns feat (1 x 10) in NATURAL order Seg_I..Seg_X, percent activated
% fibres. info: resultsDir, perDiamPAM (9 x 10), droppedSegments (1 x 10,
% segments outside Lead-DBS's amplitude-dependent pre-filter sphere, which
% OSS-DBS never sees; 0 % as in the training tables), runtime_s.
%
% Provenance: identical to CapsulePredictor 1.x (run_capsule_pipeline steps
% 1-3) and to the training pipeline (CapsPAM ApplyDiamWeightPAM via
% apply_diameter_weighting.m). Output folder:
%   <patientDir>/stimulations/native/<stimLabel>/OSS_sim_files_<rh|lh>/Results

t0 = tic;
S = build_S_from_row(row, stimLabel, ctx.options);
if ctx.verbose
    runStatus = ea_genvat_butenko(S, ctx.options);
else
    [~, runStatus] = evalc('ea_genvat_butenko(S, ctx.options)');
end
if ~runStatus(ctx.sideIdx)
    error('compute_feature_pam:ossdbs_failed', 'OSS-DBS reported failure for %s side (label=%s)', ctx.side, stimLabel);
end

resultsDir = fullfile(patientDir, 'stimulations', 'native', stimLabel, ['OSS_sim_files_', ctx.sideTag], 'Results');
[feat, ~, perDiamPAM, dropped] = extract_plic_activations(resultsDir, ctx.sideTag);   % natural order
feat = double(feat(:)');

info = struct('resultsDir', resultsDir, 'perDiamPAM', perDiamPAM, 'droppedSegments', dropped, ...
    'runtime_s', toc(t0), 'segment_order', 'natural');   % droppedSegments: outside the Lead-DBS pre-filter sphere, 0 %
end
