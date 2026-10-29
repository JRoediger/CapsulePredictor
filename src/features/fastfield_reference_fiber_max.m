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
%   1. Basis (once per patient, side and library): each per-contact template of StimFit's
%      library (eg_4D on the warped StimFit grid, V/m at simAmp) is divided by simAmp and its
%      three components are interpolated at every node of the native-space PLIC fibres
%      (scatteredInterpolant, linear, no extrapolation, on the grid points where the template
%      is finite) -- the same sampling as the training features of the StimFit-facing models
%      (CapsPAM route2_features.m). Nodes outside the StimFit box are NaN. The basis is cached
%      in <ctx.cacheDir>/fastfield_basis_<side>_<key>.mat; the key hashes the library files
%      (names, sizes, dates), so a rebuilt library invalidates the basis.
%   2. Superposition (every row, milliseconds): the field of a configuration with per-contact
%      currents I_k is the weighted vector sum of the templates. Template k was simulated with
%      contact k cathodic at simAmp and the case as return, so for a row with contact
%      percentages pct_k (negative = cathodic, IPG = case share) the 1 mA field is
%          E = sum_k (-pct_k / 100) * E_k   [E_k = template_k / simAmp]
%      which also covers bipolar rows (anodic contacts enter with a negative weight, the
%      case current cancels when IPG = 0). Floating contacts are floating in every template,
%      so the superposition is exact up to solver tolerance (validated 2026-10-29: per-fibre
%      peak ratio 0.992, |dp| <= 0.011 against a direct fractionated solve).
%   3. Per-fibre peak of the magnitude over the fibre's nodes; fibres without a finite node
%      get 0, like the lattice engine. No 1000 V/m clip: StimFit's templates carry none.
%
% The library is NOT built here. Missing files raise fastfield_reference_fiber_max:noLibrary
% with the list of absent files; run StimFit's preprocessing for the patient first, or use a
% lattice model.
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

% ---- basis: per-contact vector field at every fibre node ---------------------------------
keyStr = local_library_key(L, ctx);
basisFile = fullfile(ctx.cacheDir, sprintf('fastfield_basis_%s_%s.mat', ctx.sideTag, keyStr));
cached = isfile(basisFile);
if cached
    B = load(basisFile);
    cached = isfield(B, 'keyStr') && strcmp(B.keyStr, keyStr) && isfield(B, 'nodeE');
end
if ~cached
    B = local_build_basis(L, ctx, keyStr);
    if ~isfolder(ctx.cacheDir), mkdir(ctx.cacheDir); end
    save(basisFile, '-struct', 'B', '-v7.3');
end

% ---- superposition for this row -----------------------------------------------------------
K = ctx.numContacts; w = zeros(1, K);
for k = 1:K, w(k) = -double(row.(sprintf('c%d', k))) / 100; end       % cathodic -> positive weight
nSeg = numel(B.nodeE); fiber_max = zeros(nSeg, 100);
for s = 1:nSeg
    E = zeros(size(B.nodeE{s}, 1), 3);
    for k = find(w ~= 0), E = E + w(k) * double(B.nodeE{s}(:, :, k)); end
    mag = sqrt(sum(E .^ 2, 2)); id = B.fiberId{s};
    for f = 1:100
        v = mag(id == f); v = v(isfinite(v));
        if ~isempty(v), fiber_max(s, f) = max(v); end
    end
end
info = struct('basisFile', basisFile, 'cached', cached, 'library', L, 'reference_mA', REF_MA, ...
    'segment_order', 'natural', 'representation', 'fastfield', 'weights', w, 'runtime_s', toc(t0), 'label', '');
end


function B = local_build_basis(L, ctx, keyStr)
% One scatteredInterpolant per template component on the finite grid points, evaluated at
% all fibre nodes of all segments at once.
g = load(L.gridFile); Gn = reshape(double(g.grid_native(:, :, :, 1:3)), [], 3);
segs = ctx.segs_native; nSeg = numel(segs);
nodes = cell(nSeg, 1); fiberId = cell(nSeg, 1); nNode = zeros(nSeg, 1);
for s = 1:nSeg
    fibs = double(segs{s}); nodes{s} = fibs(:, 1:3); fiberId{s} = fibs(:, 4); nNode(s) = size(fibs, 1);
end
P = vertcat(nodes{:}); K = numel(L.templateFiles);
Eall = nan(size(P, 1), 3, K, 'single');
for k = 1:K
    t = load(L.templateFiles{k}); tpl = reshape(double(t.eg_4D), [], 3) / L.simAmp_mA;   % V/m at 1 mA on the grid
    valid = all(isfinite(tpl), 2);
    assert(nnz(valid) >= 8, 'fastfield_reference_fiber_max:emptyTemplate', 'Template %s has (almost) no finite values.', L.templateFiles{k});
    for d = 1:3
        F = scatteredInterpolant(Gn(valid, :), tpl(valid, d), 'linear', 'none');
        Eall(:, d, k) = single(F(P));
    end
end
B = struct('keyStr', keyStr, 'library', L, 'created', char(datetime('now')), 'reference_mA', 1.0, ...
    'units', 'V/m at 1 mA, per contact (cathodic, case return)', 'segment_order', 'natural');
B.nodeE = cell(nSeg, 1); B.fiberId = fiberId; o = 0;
for s = 1:nSeg, B.nodeE{s} = Eall(o + (1:nNode(s)), :, :); o = o + nNode(s); end
end


function key = local_library_key(L, ctx)
% Hash of what the basis depends on: library files (name, bytes, date), side, contact count, fibre set.
parts = {L.emodel, sprintf('%g', L.simAmp_mA), ctx.side, sprintf('%d', ctx.numContacts)};
files = [{L.gridFile}, L.templateFiles];
for i = 1:numel(files)
    d = dir(files{i}); parts{end + 1} = sprintf('%s|%d|%s', d.name, d.bytes, d.date); %#ok<AGROW>
end
nn = cellfun(@(s) size(s, 1), ctx.segs_native); parts{end + 1} = mat2str(nn(:)');
md = java.security.MessageDigest.getInstance('MD5');
bytes = typecast(md.digest(uint8(strjoin(parts, ';'))), 'uint8');
key = lower(reshape(dec2hex(bytes, 2)', 1, [])); key = key(1:10);
end
