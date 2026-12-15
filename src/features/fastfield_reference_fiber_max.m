function [fiber_max, info] = fastfield_reference_fiber_max(row, patientDir, ctx)
% FASTFIELD_REFERENCE_FIBER_MAX  Per-fibre peak field per PLIC segment at 1 mA for any contact
% configuration, superposed from the patient's StimFit E-field library ("fastfield" representation).
%
%   [fiber_max, info] = fastfield_reference_fiber_max(row, patientDir, ctx)
%
%   fiber_max  [10 x 100] V/m at 1.0 mA, NATURAL segment order Seg_I..Seg_X, fibres 1..100
%   info       basisFile, cached (basis served from disk), library (stimfit_library_paths),
%              reference_mA (1.0), segment_order 'natural', representation 'fastfield',
%              weights (1 x K per-contact factors of the superposition), runtime_s
%
% How it works
%   1. Basis (once per patient, side and library, fastfield_basis): each per-contact template of
%      StimFit's library (eg_4D on the warped StimFit grid, V/m at simAmp) is divided by simAmp
%      and its three components are interpolated at the native-space PLIC fibre nodes -- the same
%      sampling as the training features of the StimFit-facing models (CapsPAM route2_features.m).
%      Cached in <ctx.cacheDir>/fastfield_basis_<side>_<key>.mat; the key hashes the library files
%      (names, sizes, dates) and the fibre nodes, so a rebuilt library or a redone normalisation
%      invalidates the basis. The StimFit API (capsule_load) uses the same cache file.
%   2. Superposition (every row, milliseconds, fastfield_superpose): the field of a configuration
%      with per-contact currents I_k is the weighted vector sum of the templates. Template k was
%      simulated with contact k cathodic at simAmp and the case as return, so for a row with
%      contact percentages pct_k (negative = cathodic, IPG = case share) the 1 mA field is
%          E = sum_k (-pct_k / 100) * E_k   [E_k = template_k / simAmp]
%      which also covers bipolar rows (anodic contacts enter with a negative weight, the case
%      current cancels when IPG = 0). Floating contacts are floating in every template, so the
%      superposition is exact up to solver tolerance (validated 2026-10-29: per-fibre peak ratio
%      0.992, |dp| <= 0.011 against a direct fractionated solve).
%   3. Per-fibre peak of the magnitude over the fibre's nodes; fibres without a finite node get 0,
%      like the lattice engine. No 1000 V/m clip: StimFit's templates carry none.
%
% The library is NOT built here. Missing files raise fastfield_reference_fiber_max:noLibrary
% with the list of absent files; run StimFit's preprocessing for the patient first, or use a
% lattice model. A library whose side stamps name another patient or side, or whose template
% maxima are more than 0.5 mm from the contacts of the current reconstruction (computed before the
% electrode was re-localised), raises fastfield_reference_fiber_max:libraryMismatch
% (fastfield_library_check; info.libraryCheck holds the distances).
REF_MA = 1.0;
if istable(row), row = table2struct(row); end
t0 = tic;
conductor = 'spm';
if isfield(ctx, 'conductor') && ~isempty(ctx.conductor), conductor = ctx.conductor; end
opts = struct(); if isfield(ctx, 'stimfit'), opts = ctx.stimfit; end
L = stimfit_library_paths(patientDir, ctx.side, conductor, ctx.numContacts, opts);
if ~L.complete
    error('fastfield_reference_fiber_max:noLibrary', ...
        ['StimFit E-field library incomplete for %s side of %s (missing: %s). Run StimFit''s preprocessing ' ...
         '(generate_EF_in_native_ossdbs / warpmodeltonative) for this patient first, or choose a lattice model.'], ...
        ctx.side, patientDir, strjoin(L.missing, ', '));
end
B = fastfield_basis(L, ctx.segs_native, 'CacheDir', ctx.cacheDir, 'Tag', ctx.sideTag);
chk = fastfield_library_check(B, ctx, patientDir);
if ~chk.ok
    error('fastfield_reference_fiber_max:libraryMismatch', '%s', chk.message);
end
K = ctx.numContacts; w = zeros(1, K);
for k = 1:K, w(k) = -double(row.(sprintf('c%d', k))) / 100; end       % cathodic -> positive weight
fiber_max = fastfield_superpose(B, w);
info = struct('basisFile', B.file, 'cached', B.cached, 'library', L, 'reference_mA', REF_MA, ...
    'segment_order', 'natural', 'representation', 'fastfield', 'weights', w, 'runtime_s', toc(t0), 'label', '', ...
    'libraryCheck', chk);
end
