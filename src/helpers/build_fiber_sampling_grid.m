function [fiberCoords, fiberID_all] = build_fiber_sampling_grid(patientfolder, side, spacingMM, distThreshMM, layout)
% BUILD_FIBER_SAMPLING_GRID  Canonical, contact/candidate-independent
% sampling points along each fiber of the reduced-tract merged connectome.
%
% Rationale: OSS-DBS's own per-run axon discretization (Axon_state files)
% centers NEURON compartments relative to whichever contact is active in
% that run -- confirmed empirically to shift a fiber's node positions by
% up to ~8.8mm depending on which single contact was stimulated. Reusing
% one contact's Axon_state coordinates as a shared reference for building
% a surrogate field basis (the original, buggy approach) silently
% mispairs field values with activation labels for every other contact,
% corrupting the fitted model's decision boundary -- see
% project_optimizer_surrogate_caching_idea memory for the full
% investigation and diagnosis.
%
% Fix: since the surrogate uses max-field-along-a-fiber as a statistical
% predictor (not a NEURON simulation), it doesn't need to match OSS-DBS's
% per-run discretization at all -- only needs to sample densely enough to
% reliably capture the true field peak. This builds ONE fixed sampling
% grid per (patient,side), defined purely from patient anatomy (the raw
% tractography streamline geometry, independent of any specific
% simulation run) and electrode geometry (contact locations), used
% identically for every contact, every candidate, and both training and
% inference -- eliminating the "whose centering do we trust" question
% entirely rather than picking a better compromise reference.
%
% Inputs
%   patientfolder - Lead-DBS BIDS subject derivative folder
%   side          - 1 (right) or 2 (left), StimFit's sidename convention
%   spacingMM     - (optional) arc-length spacing between resampled
%                   points along each fiber; default 0.1mm
%   distThreshMM  - (optional) keep only points within this Euclidean
%                   distance of any contact; default 10mm
%   layout        - (optional) StimFit's sf.io.layout struct for this patient;
%                   layout.tractsFile{side} is the native tract file. Empty
%                   (default): <patientfolder>/StimFit/native/tract_coords_native_<side>.mat
%
% Outputs
%   fiberCoords - (N x 3) native mm coordinates, N = sum of retained
%                 points across all fibers
%   fiberID_all - (N x 1) matching streamline ID per point (training
%                 column order boundaries, same convention as
%                 pam_boundaries)

if nargin < 3 || isempty(spacingMM), spacingMM = 0.1; end
if nargin < 4 || isempty(distThreshMM), distThreshMM = 10; end
if nargin < 5, layout = []; end

sideStr = {'right','left'};
sideTag = sideStr{side};

if exist('ea_get_reconstruction', 'file') ~= 2
    addpath('D:\StimFit_v2'); addpath(genpath('D:\StimFit_v2'));
end

% Electrode contact coordinates, native space.
[~,subj_label,~] = fileparts(patientfolder);
recon_pth = fullfile(patientfolder,'reconstruction',[subj_label,'_desc-reconstruction.mat']);
reconst = ea_get_reconstruction(recon_pth);
contactCoords = reconst.reco.native.coords_mm{1,side};   % (nconts x 3)

% Raw, contact-independent tractography streamline geometry, already
% warped to native space and cached by stimfit_main.m's model-warp step
% (analogous to grid_native_<side>.mat) -- see warp_tracts_to_native.m.
if isempty(layout)
    pth_tracts = fullfile(patientfolder,'StimFit','native',['tract_coords_native_',sideTag,'.mat']);
else
    pth_tracts = layout.tractsFile{side};
end
assert(isfile(pth_tracts), 'build_fiber_sampling_grid:noNativeTracts', ...
    'Missing native-space tract coordinates: %s -- run stimfit_main with options.PAMuseSurrogate=true first (its model-warp step builds this).', pth_tracts);
tractData = load(pth_tracts, 'fibers_native');
rawFibers = double(tractData.fibers_native);   % (Npts x 4): x,y,z,fiberID (native mm)
fiberIDs = unique(rawFibers(:,4));

fiberCoords = [];
fiberID_all = [];
for fi = 1:numel(fiberIDs)
    pts = rawFibers(rawFibers(:,4) == fiberIDs(fi), 1:3);
    if size(pts,1) < 2, continue; end

    seglen = vecnorm(diff(pts,1,1), 2, 2);
    arclen = [0; cumsum(seglen)];
    totalLen = arclen(end);
    if totalLen <= 0, continue; end

    nSamples = max(2, round(totalLen/spacingMM) + 1);
    sampleArclen = linspace(0, totalLen, nSamples)';
    resampled = interp1(arclen, pts, sampleArclen, 'linear');

    d = pdist2(resampled, contactCoords);
    keep = min(d, [], 2) < distThreshMM;
    if ~any(keep)
        warning('build_fiber_sampling_grid:noPointsNearContacts', ...
            'Fiber %d has no resampled points within %.1fmm of any contact -- skipped.', fiberIDs(fi), distThreshMM);
        continue;
    end

    fiberCoords = [fiberCoords; resampled(keep,:)]; %#ok<AGROW>
    fiberID_all = [fiberID_all; repmat(fiberIDs(fi), sum(keep), 1)]; %#ok<AGROW>
end
end
