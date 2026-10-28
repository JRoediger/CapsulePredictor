function [fiber_max, info] = efield_reference_fiber_max(row, patientDir, ctx)
% EFIELD_REFERENCE_FIBER_MAX  Per-fibre peak |E| per PLIC segment at the
% 1.0 mA reference current, shared by the VTA and E-field engines.
%
%   [fiber_max, info] = efield_reference_fiber_max(row, patientDir, ctx)
%
% One OSS-DBS E-field solve per contact configuration (hemisphere, contact
% percentages, IPG), cached on disk, independent of the row amplitude. The
% volume conductor is linear, so the field at amplitude A is
% fiber_max * A / 1.0 (training convention: all cohort fields were solved at
% 1.0 mA and scaled; Lead-DBS caps the exported components at 1000 V/m
% before int16 storage, so scaling AFTER the cap reproduces the training
% features; solving at the row amplitude would not).
%
% Returns fiber_max (10 x 100) in NATURAL segment order, V/m at 1.0 mA.
% Fibres with no sample point inside the solved window get 0.
%
% OSS-DBS configuration: ctx.options (training-time, SPM + Cole-Cole 4,
% electrode removed) with calcPAM = 0 and calcVAT = 1, i.e. the same volume
% conductor as the PAM run and as the paper's ablation fields.
% Output files (written by Lead-DBS ea_convert_ossdbs_VTAs):
%   <patientDir>/stimulations/native/<label>/sub-<id>_sim-4D_efield_model-ossdbs_hemi-<R|L>.nii
% Cache:
%   <ctx.cacheDir>/efield_ref_<key>.mat   (fiber_max, label, nii, date)

REF_MA = 1.0;
if istable(row), row = table2struct(row); end

% Cache key from the contact configuration only.
pct = zeros(1, ctx.numContacts);
for k = 1:ctx.numContacts, pct(k) = double(row.(sprintf('c%d', k))); end
ipg = double(row.IPG);
keyStr = sprintf('%s|%s|%s', ctx.side, mat2str(pct, 6), mat2str(ipg, 6));
key = local_hash(keyStr);
label = sprintf('CapsulePredictor_efield1mA_%s_%s', ctx.sideTag, key);
cacheFile = fullfile(ctx.cacheDir, sprintf('efield_ref_%s_%s.mat', ctx.sideTag, key));

if isfile(cacheFile)
    c = load(cacheFile);
    if isfield(c, 'fiber_max') && isequal(size(c.fiber_max), [10 100]) && strcmp(c.keyStr, keyStr)
        fiber_max = c.fiber_max;
        info = struct('label', c.label, 'nii', c.nii, 'cached', true, 'reference_mA', REF_MA, 'segment_order', 'natural');
        return
    end
end

% Reference solve at 1.0 mA with the row's contact configuration.
t0 = tic;
rowRef = row; rowRef.Amplitude_mA = REF_MA;
opt = ctx.options;
vs = opt.prefs.machine.vatsettings;
vs.butenko_calcPAM   = 0;
vs.butenko_calcVAT   = 1;
vs.butenko_prob_PAM  = 0;
vs.butenko_N_samples = 1;
opt.prefs.machine.vatsettings = vs;

S = build_S_from_row(rowRef, label, opt);
if ctx.verbose
    runStatus = ea_genvat_butenko(S, opt);
else
    [~, runStatus] = evalc('ea_genvat_butenko(S, opt)');
end
if ~runStatus(ctx.sideIdx)
    error('efield_reference_fiber_max:ossdbs_failed', 'OSS-DBS E-field run failed for %s side (label=%s)', ctx.side, label);
end

nii = fullfile(patientDir, 'stimulations', 'native', label, ...
    sprintf('sub-%s_sim-4D_efield_model-ossdbs_hemi-%s.nii', ctx.subjId, ctx.hemiLabel));
assert(isfile(nii), 'efield_reference_fiber_max:no_nii', '4D E-field file not found: %s', nii);

fiber_max = fiber_max_from_4d_nii(nii, ctx.segs_native);      % natural order, V/m

if ~isfolder(ctx.cacheDir), mkdir(ctx.cacheDir); end
c = struct('fiber_max', fiber_max, 'keyStr', keyStr, 'label', label, 'nii', nii, ...
    'reference_mA', REF_MA, 'date', char(datetime('now')), 'segment_order', 'natural');
save(cacheFile, '-struct', 'c');
info = struct('label', label, 'nii', nii, 'cached', false, 'reference_mA', REF_MA, 'runtime_s', toc(t0), 'segment_order', 'natural');
end


function h = local_hash(str)
% Short, stable hash of the configuration string (first 10 hex chars of MD5).
md = java.security.MessageDigest.getInstance('MD5');
bytes = typecast(md.digest(uint8(str)), 'uint8');
h = lower(reshape(dec2hex(bytes, 2)', 1, []));
h = h(1:10);
end
