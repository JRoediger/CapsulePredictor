function cache = build_capsule_surrogate(patientfolder, side, pam_options, pam_boundaries, pam_cfgLabel, pam_model, amplitudes, nconts, forceRebuild, layout)
% BUILD_CAPSULE_SURROGATE  One-time (per patient, per side) construction of
% the fast capsule side-effect surrogate used by sideeffcapsule_surrogate
% in stimfit_main.m:
%   1. A per-contact field-at-fiber basis, reusing the already-computed
%      ra/tr E-field templates (generate_EF_in_native_ossdbs.m) via
%      get_StimFit_grid_field.m -- no new OSS-DBS calls. Any candidate
%      current vector's per-fiber field is then a cheap linear
%      superposition of this basis.
%   2. Per-tract logistic point-estimate models (Activated ~ MaxField),
%      fit on ALL of monrev's per-fiber ground truth (all contacts, all
%      amplitudes -- NOT held out, this is the production fit).
%   3. Per-tract GPs + empirical tract-residual correlation matrix
%      (fit_capsule_surrogate_gps.m), calibrated from monrev's own
%      leave-one-setting-out residuals, for flip-probability estimation.
%
% Requires monrev to have already run with options.PAMuseStimSetsBatch
% (build_monrev_stimsets_batch.m), which produces the per-fiber
% Axon_state_Combined_<cfgLabel>_<side>_<ai>.mat ground truth this
% function reads directly -- no new bottom-up calls of any kind.
%
% See project_optimizer_surrogate_caching_idea memory for the full
% validation history: per-tract LOPO AUC ~0.96-0.98, full-8-contact
% leave-one-setting-out final-probability corr=0.989/MAE=2.9pp, joint-GP
% flip-probability (this cache's Phase-4 output) catches 21/21 real
% constraint-decision flips escalating only 12-14% of settings in offline
% validation, at flipThreshold in [0.01, 0.05].
%
% Inputs
%   patientfolder - Lead-DBS BIDS subject derivative folder
%   side          - 1 (right) or 2 (left), StimFit's sidename convention
%   pam_options   - from build_options_for_pam_reduced.m
%   pam_boundaries - from build_options_for_pam_reduced.m (training column
%                   order [VII, V, I]; struct array with .tract, .startIdx, .endIdx)
%   pam_cfgLabel  - from build_options_for_pam_reduced.m
%   pam_model     - trained_model_reduced_diam4_IVVII.mat contents
%   amplitudes    - (1 x nampl) mA values, options.ampl
%   nconts        - number of contacts on the electrode
%   forceRebuild  - (optional) true to ignore any existing on-disk cache; default false
%   layout        - (optional) StimFit's sf.io.layout struct for this patient: where
%                   the native grid, the tract coordinates, the E-field templates and
%                   this cache are (layout.gridFile, .tractsFile, .efieldDir,
%                   .surrogateFile, each {right,left}). Empty (default): the
%                   pre-2026-10 StimFit/native tree, as before.
%
% Output
%   cache - struct, also saved to layout.surrogateFile{side}; without a layout to
%           <patientfolder>/StimFit/native/<emodel>/capsule_surrogate_<side>.mat

if nargin < 9 || isempty(forceRebuild), forceRebuild = false; end
if nargin < 10, layout = []; end

sideStr = {'right','left'}; sideCode = {'rh','lh'};
sideTag = sideStr{side};

emodel = 'elmov_mA_Heterogeneous_ColeCole4';   % ra/tr E-field template folder name
simAmp = 5.0;                                   % reference amplitude baked into those templates (generate_EF_in_native_ossdbs.m)

if isempty(layout)
    cacheDir  = fullfile(patientfolder, 'StimFit', 'native', emodel);
    cacheFile = fullfile(cacheDir, sprintf('capsule_surrogate_%s.mat', sideTag));
else
    cacheFile = layout.surrogateFile{side};
    cacheDir  = fileparts(cacheFile);
end

if ~forceRebuild && isfile(cacheFile)
    cache = load(cacheFile);
    return;
end

if exist('get_StimFit_grid_field', 'file') ~= 2
    addpath('D:\StimFit_v2\EF_model');
end

nTracts = numel(pam_boundaries);
tractNames = {pam_boundaries.tract};

%% Phase 2: fixed, contact/candidate-independent fiber sampling grid + per-contact field basis
% Sampling points are defined ONCE from patient anatomy alone (raw
% tractography streamline geometry, warped to native space by
% stimfit_main.m's model-warp step -- see warp_tracts_to_native.m) and
% electrode geometry (evenly spaced along each fiber, kept within 10mm of
% any contact) -- see build_fiber_sampling_grid.m. This deliberately does
% NOT reuse any single contact's Axon_state coordinates: OSS-DBS's own
% axon-centering shifts a fiber's NEURON-discretized node positions by up
% to ~8.8mm depending on which contact is active, so borrowing one
% contact's coordinates as a shared reference (the original, buggy
% approach) silently mispaired field values with activation labels for
% every other contact, corrupting the fitted model's decision boundary --
% see project_optimizer_surrogate_caching_idea memory for the full
% investigation.
[fiberCoords, fiberID_all] = build_fiber_sampling_grid(patientfolder, side, [], [], layout);
uniqueFiberIDs = unique(fiberID_all);

FieldBasis = nan(size(fiberCoords,1), nconts);
for ci = 1:nconts
    if isempty(layout)
        FieldBasis(:,ci) = get_StimFit_grid_field(patientfolder, sideTag, ci, fiberCoords, emodel);
    else
        FieldBasis(:,ci) = get_StimFit_grid_field(patientfolder, sideTag, ci, fiberCoords, emodel, layout);
    end
end

% Max field per fiber at the simAmp reference, per contact -- computed
% once on our fixed grid, reused across all amplitudes via linear scaling.
[~,~,icFiber] = unique(fiberID_all);
maxF_ref = nan(numel(uniqueFiberIDs), nconts);
for ci = 1:nconts
    maxF_ref(:,ci) = accumarray(icFiber, FieldBasis(:,ci), [], @max);
end

% Which tract each of our canonical fibers belongs to.
fiberTractIdx = nan(numel(uniqueFiberIDs),1);
for k = 1:nTracts
    b = pam_boundaries(k);
    fiberTractIdx(uniqueFiberIDs >= b.startIdx & uniqueFiberIDs <= b.endIdx) = k;
end

%% Phase 3 data: pool per-fiber (field, activation) pairs across all contacts/amplitudes
nampl = numel(amplitudes);
allContact = []; allAmp = []; allFiberID = []; allTract = {}; allMaxField = []; allActivated = [];

for ci = 1:nconts
    for ai = 1:nampl
        axonFile = fullfile(patientfolder, 'stimulations', 'native', ...
            sprintf('MonrevStimSetsBatch_%s_c%d', sideTag, ci), ['OSS_sim_files_', sideCode{side}], 'Results', ...
            sprintf('Axon_state_Combined_%s_%s_%d.mat', pam_cfgLabel, sideTag, ai-1));
        if ~isfile(axonFile), continue; end
        a = load(axonFile);

        % Per-fiber activation/damage status from THIS setting's own
        % Axon_state file -- a simple per-fiber-ID lookup ("was fiber K
        % activated/damaged anywhere"), deliberately decoupled from our
        % fixed sampling grid's point positions (no point-level alignment
        % needed or assumed between the two).
        [aFiberIDs, ~, aIc] = unique(a.fibers(:,4));
        aActivated = accumarray(aIc, a.fibers(:,5)==1, [], @any);
        aDamaged   = accumarray(aIc, a.fibers(:,5)==-1, [], @any);
        [tf, loc] = ismember(uniqueFiberIDs, aFiberIDs);

        for fi = 1:numel(uniqueFiberIDs)
            if ~tf(fi), continue; end   % fiber absent from this Axon_state file (unexpected, skip defensively)
            if aDamaged(loc(fi)), continue; end   % exclude damaged fibers as training examples
            tIdx = fiberTractIdx(fi);
            if isnan(tIdx), continue; end
            maxF = maxF_ref(fi,ci) * (amplitudes(ai) / simAmp);
            if isnan(maxF), continue; end

            allContact(end+1)  = ci; %#ok<AGROW>
            allAmp(end+1)      = amplitudes(ai); %#ok<AGROW>
            allFiberID(end+1)  = uniqueFiberIDs(fi); %#ok<AGROW>
            allTract{end+1}    = tractNames{tIdx}; %#ok<AGROW>
            allMaxField(end+1) = maxF; %#ok<AGROW>
            allActivated(end+1)= aActivated(loc(fi)); %#ok<AGROW>
        end
    end
end

T = table(allContact', allAmp', allFiberID', allTract', allMaxField', allActivated', ...
    'VariableNames', {'Contact','Amp','FiberID','Tract','MaxField','Activated'});

% Phase 3: production per-tract MIXED-EFFECTS models, fit on ALL data (not
% held out): Activated ~ MaxField + (MaxField|Contact) -- a shared
% population dose-response curve (fixed effects) plus a per-contact
% random intercept+slope. Confirmed necessary, not optional: isolated
% per-contact fits show genuinely different field-to-activation
% thresholds across contacts on the same electrode (e.g. one contact
% needing far less field than the others for the same activation
% probability -- not a coordinate artifact, real ground-truth data), so a
% single pooled fixed-effects curve systematically miscalibrates outlier
% contacts. See project_optimizer_surrogate_caching_idea memory.
%
% tractModels.(tract) stores fixedIntercept/fixedSlope plus a (nconts x 2)
% contactCoefs matrix of each contact's EFFECTIVE (fixed+random)
% [intercept, slope] -- not the GeneralizedLinearMixedModel object itself,
% since inference (estimate_capsule_surrogate.m) needs a per-fiber
% WEIGHTED BLEND of contacts' coefficients for multi-contact candidates
% (weighted by each active contact's share of the field at that fiber's
% peak point), which needs direct access to the numeric coefficients, not
% just predict().
tractModels = struct();
for k = 1:nTracts
    sub = T(strcmp(T.Tract, tractNames{k}), :);
    sub.Contact = categorical(sub.Contact, 1:nconts);
    mdl = fitglme(sub, 'Activated ~ MaxField + (MaxField|Contact)', 'Distribution', 'binomial');

    fe = fixedEffects(mdl);
    [re, reNames] = randomEffects(mdl);
    contactCoefs = repmat([fe(1), fe(2)], nconts, 1);   % fallback = fixed effects, for any contact absent from training
    for ci = 1:nconts
        isInt   = strcmp(reNames.Name,'(Intercept)') & string(reNames.Level)==num2str(ci);
        isSlope = strcmp(reNames.Name,'MaxField')    & string(reNames.Level)==num2str(ci);
        if any(isInt) && any(isSlope)
            contactCoefs(ci,1) = fe(1) + re(isInt);
            contactCoefs(ci,2) = fe(2) + re(isSlope);
        end
    end

    tractModels.(tractNames{k}) = struct('fixedIntercept', fe(1), 'fixedSlope', fe(2), 'contactCoefs', contactCoefs);
end

%% Phase 4 calibration data: leave-one-setting-out real vs. estimated wPAM.
% "Real" wPAM here matches PRODUCTION's own convention exactly
% (extract_reduced_plic_activations.m / extract_stimsets_batch_activations.m:
% nAct/numel(ALL streamIDs in range), damaged fibers NOT excluded from the
% denominator) -- deliberately different from T's per-fiber training rows
% (which do exclude damaged fibers as training examples), so the GP is
% calibrated against exactly the quantity a real escalated bottom-up call
% will report. Damaged fibers are rare (~1/300 in this session's data), so
% this is a correctness detail, not expected to move any numbers much.
settingKeys = unique(T(:,{'Contact','Amp'}), 'rows');
nSettings = height(settingKeys);
EstW  = nan(nSettings, nTracts);
RealW = nan(nSettings, nTracts);

for si = 1:nSettings
    ci = settingKeys.Contact(si);
    ampVal = settingKeys.Amp(si);
    ai = find(amplitudes == ampVal, 1);
    axonFile = fullfile(patientfolder, 'stimulations', 'native', ...
        sprintf('MonrevStimSetsBatch_%s_c%d', sideTag, ci), ['OSS_sim_files_', sideCode{side}], 'Results', ...
        sprintf('Axon_state_Combined_%s_%s_%d.mat', pam_cfgLabel, sideTag, ai-1));
    a = load(axonFile);

    for k = 1:nTracts
        b = pam_boundaries(k);
        rows = a.fibers(:,4) >= b.startIdx & a.fibers(:,4) <= b.endIdx;
        streamIDs = unique(a.fibers(rows,4));
        nAct = 0;
        for sidx = streamIDs'
            pts = a.fibers(:,4) == sidx;
            if any(a.fibers(pts,5) == 1), nAct = nAct + 1; end
        end
        RealW(si,k) = 100 * nAct / numel(streamIDs);

        testMask  = strcmp(T.Tract, tractNames{k}) & T.Contact==ci & T.Amp==ampVal;
        trainMask = strcmp(T.Tract, tractNames{k}) & ~(T.Contact==ci & T.Amp==ampVal);
        if sum(testMask)==0 || sum(trainMask)==0, continue; end
        % Held out only this (Contact,Amp) setting -- contact ci's OTHER
        % amplitudes remain in trainMask, so its own random effect is
        % still estimated from real data, not just the fixed effects.
        % predict() on a GLME automatically uses the matching group's
        % random effect for a known Contact level.
        subTrain = T(trainMask,:); subTrain.Contact = categorical(subTrain.Contact, 1:nconts);
        subTest  = T(testMask,:);  subTest.Contact  = categorical(subTest.Contact, 1:nconts);
        mdlLoo = fitglme(subTrain, 'Activated ~ MaxField + (MaxField|Contact)', 'Distribution', 'binomial');
        EstW(si,k) = 100 * mean(predict(mdlLoo, subTest));
    end
end

Resid = RealW - EstW;
validRows = all(~isnan(Resid), 2);
EstW_calib   = EstW(validRows,:);
RealW_calib  = RealW(validRows,:);
Resid_calib  = Resid(validRows,:);
settingKeys_calib = settingKeys(validRows,:);   % (Contact,Amp) per calibration row, for downstream validation/analysis

[gps, Rcorr] = fit_capsule_surrogate_gps(EstW_calib, Resid_calib);

%% Assemble and save
cache = struct();
cache.FieldBasis   = FieldBasis;
cache.fiberCoords  = fiberCoords;
cache.fiberID_all  = fiberID_all;
cache.simAmp       = simAmp;
cache.tractNames   = tractNames;
cache.boundaries   = pam_boundaries;
cache.tractModels  = tractModels;
cache.gps          = gps;
cache.Rcorr        = Rcorr;
cache.T            = T;             % pooled per-fiber training table (for incremental updates)
cache.EstW_calib   = EstW_calib;    % GP training inputs (for incremental updates)
cache.RealW_calib  = RealW_calib;   % ground-truth wPAM per calibration row (for validation/analysis)
cache.Resid_calib  = Resid_calib;   % GP training targets (for incremental updates)
cache.settingKeys_calib = settingKeys_calib;   % (Contact,Amp) per calibration row, aligned with EstW_calib/RealW_calib/Resid_calib
cache.side         = sideTag;
cache.builtDate    = datetime('now');

if ~exist(cacheDir, 'dir'), mkdir(cacheDir); end
save(cacheFile, '-struct', 'cache');
end
