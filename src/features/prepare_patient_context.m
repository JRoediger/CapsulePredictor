function ctx = prepare_patient_context(patientDir, side, verbose, conductor, light)
% PREPARE_PATIENT_CONTEXT  Everything the feature engines need for one
% patient hemisphere, computed once and reused across StimTable rows.
%
%   ctx = prepare_patient_context(patientDir, side)
%   ctx = prepare_patient_context(patientDir, side, verbose)
%   ctx = prepare_patient_context(patientDir, side, verbose, conductor)   'spm' (default) | 'homogeneous'
%   ctx = prepare_patient_context(patientDir, side, verbose, conductor, true)   light context
%
% A light context serves the engines that run no OSS-DBS (fastfield, distance): reconstruction,
% contact count and warped PLIC only -- no OSS-DBS options, no environment check or install, no
% connectome install. ctx.light records it; run_capsule_pipeline builds a full context when a
% simulation model follows on the same hemisphere.
%
% Inputs
%   patientDir - Lead-DBS BIDS subject derivative folder (.../leaddbs/sub-XXX)
%   side       - 'left' | 'right'
%   verbose    - logical (default false): let OSS-DBS / Lead-DBS print
%
% Output ctx (struct)
%   .patientDir, .subjId
%   .side ('left'/'right'), .sideIdx (1 = right, 2 = left, Lead-DBS order),
%   .sideTag ('rh'/'lh'), .hemiLabel ('R'/'L')
%   .reco          reconstruction struct (reco.scrf.coords_mm is what the
%                  distance engine uses; pre-brainshift native space)
%   .hasScrf       true if reco.scrf.coords_mm{sideIdx} has >= 1 contact
%   .options       Lead-DBS options from build_options_for_pam(patientDir)
%                  (training-time OSS-DBS settings, in-memory env hook); empty struct when light
%   .numContacts   from options.elspec (light: elspec of the hemisphere's electrode model)
%   .light, .conductor
%   .segs_native   {1 x 10} native-space PLIC segments in NATURAL order
%                  (segs_native{1} = Seg_I ... {10} = Seg_X), [N x 4] x,y,z,fiberID
%   .cacheDir      <patientDir>/stimulations/predictions/MotorContractions_Roediger2026/capsule_cache
%   .verbose
%
% The native PLIC warp uses Lead-DBS's forward normalisation (ea_map_coords
% with the patient's forwardTransform stub) and lands in the same
% pre-brainshift native space as reco.scrf.coords_mm and the native OSS-DBS
% field files. Per-segment results are cached in
% <patientDir>/miscellaneous/invnorm_sahin_cst/<lh|rh>/CSTd_<k>.mat, the
% same files CapsPAM writes, so a patient already processed by the training
% pipeline is not re-warped (see warp_plic_segments_to_native.m).

if nargin < 3 || isempty(verbose), verbose = false; end
side = lower(char(string(side)));
assert(any(strcmp(side, {'left', 'right'})), 'side must be ''left'' or ''right''');
assert(isfolder(patientDir), 'Patient folder not found: %s', patientDir);

ctx = struct();
ctx.patientDir = char(patientDir);
ctx.side       = side;
ctx.verbose    = logical(verbose);
switch side
    case 'right', ctx.sideIdx = 1; ctx.sideTag = 'rh'; ctx.hemiLabel = 'R';
    case 'left',  ctx.sideIdx = 2; ctx.sideTag = 'lh'; ctx.hemiLabel = 'L';
end

% Reconstruction
recoFiles = dir(fullfile(patientDir, 'reconstruction', '*_desc-reconstruction.mat'));
recoFiles = recoFiles(~startsWith({recoFiles.name}, '.'));
assert(~isempty(recoFiles), 'prepare_patient_context:no_recon', 'No reconstruction file in %s/reconstruction/', patientDir);
r = load(fullfile(recoFiles(1).folder, recoFiles(1).name));
ctx.reco = r.reco;
ctx.hasScrf = isfield(ctx.reco, 'scrf') && isfield(ctx.reco.scrf, 'coords_mm') && ...
    numel(ctx.reco.scrf.coords_mm) >= ctx.sideIdx && ~isempty(ctx.reco.scrf.coords_mm{ctx.sideIdx});

if nargin < 4 || isempty(conductor), conductor = 'spm'; end
if nargin < 5 || isempty(light), light = false; end
ctx.conductor = conductor;
ctx.light     = logical(light);
if ctx.light
    % Contact count from the hemisphere's electrode model, as the GUI does for the StimTable.
    elmodel = '';
    if numel(ctx.reco.props) >= ctx.sideIdx, elmodel = ctx.reco.props(ctx.sideIdx).elmodel; end
    if isempty(elmodel), elmodel = ea_get_first_notempty_elmodel(ctx.reco.props); end
    o = ea_resolve_elspec(struct('elmodel', elmodel));
    [~, folder]     = fileparts(strip(char(patientDir), 'right', filesep));
    ctx.options     = struct();
    ctx.subjId      = regexprep(folder, '^sub-', '');
    ctx.numContacts = o.elspec.numContacts;
else
    % Lead-DBS options (training-time OSS-DBS configuration; the environment
    % hook options.prefs.ext_oss_env is set inside build_options_for_pam).
    ctx.options     = build_options_for_pam(patientDir, 'Conductor', conductor);
    % The bundled PLIC_Sahin2026 connectome must sit in <leaddbs>/connectomes for OSS-DBS to find it.
    % The GUI installs it on launch; headless callers (run_capsule_pipeline, self-test) get the same
    % idempotent no-op here. Found in the 0.2.0 upstream smoke test: a fresh Lead-DBS checkout without
    % the connectome yields "No fibers found" and no PAM result.
    ensure_connectome_installed();
    ctx.subjId      = ctx.options.subj.subjId;
    ctx.numContacts = ctx.options.elspec.numContacts;
end

% Native-space PLIC segments, natural order.
ctx.segs_native = warp_plic_segments_to_native(patientDir, side);

ctx.cacheDir = fullfile(patientDir, 'stimulations', 'predictions', 'MotorContractions_Roediger2026', 'capsule_cache');
end
