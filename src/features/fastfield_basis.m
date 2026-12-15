function B = fastfield_basis(L, segs, varargin)
% FASTFIELD_BASIS  The precomputation of the fastfield superposition: every per-contact E-field
% template of a StimFit library sampled at the PLIC fibre nodes, cached.
%
%   B = fastfield_basis(L, segs)                                   % build, no cache
%   B = fastfield_basis(L, segs, 'CacheFile', f)                   % one file; rebuilt when its key differs
%   B = fastfield_basis(L, segs, 'CacheDir', d, 'Tag', 'lh')       % <d>/fastfield_basis_<tag>_<key>.mat
%
%   L     library: gridFile, templateFiles (1 x K), simAmp_mA (stimfit_library_paths, or StimFit)
%   segs  {1 x 10} native-space PLIC segments, natural order Seg_I..Seg_X, [N x 4] x, y, z, fibre id 1..100
%
%   B     key        hash of what the basis depends on (format, library files, simAmp, K, fibre nodes)
%         K          number of contacts
%         Ex, Ey, Ez [nNode x K] double, V/m at 1 mA per contact (cathodic, case return); 0 where the
%                    template is not finite at a node
%         partialRows      nodes finite for some contacts only (templates with different NaN regions)
%         partialNotFinite [numel(partialRows) x K] double, 1 where that contact is not finite
%         idx        [maxNodes x 1000] int32 row indices into the node rows per fibre, padded with
%                    nNode + 1; fibre column (s - 1) * 100 + f (segment s, fibre f)
%         nNodeAll, nNode   fibre nodes in total / kept
%         templateMax [K x 3] centroid of each template's 100 strongest grid points (native mm): where
%                    the field of contact k peaks, checked against the reconstruction by
%                    fastfield_library_check
%         sideStamps [K+1 x 1] struct (subject, side) of StimFit's side stamps, grid then templates;
%                    empty fields where a file carries none
%         file, cached, runtime_s
%
% Sampling (unchanged since the training features, CapsPAM route2_features.m): each template eg_4D
% (V/m at simAmp on the warped StimFit grid) is divided by simAmp and its three components are
% interpolated at the fibre nodes (scatteredInterpolant, linear, no extrapolation, on the grid
% points where the template is finite). Nodes outside the grid's bounding box cannot lie inside
% the interpolant's hull and are not evaluated; nodes not finite for any contact are dropped. Both
% are exact: such nodes never enter a per-fibre peak (fastfield_superpose). Templates sharing one
% finite mask share one triangulation (identical interpolation, ~8x faster).
p = inputParser;
p.addParameter('CacheFile', '', @(x) ischar(x) || isstring(x));
p.addParameter('CacheDir', '', @(x) ischar(x) || isstring(x));
p.addParameter('Tag', 'x', @(x) ischar(x) || isstring(x));
p.parse(varargin{:});
o = p.Results;
t0 = tic;
K = numel(L.templateFiles);
key = local_key(L, segs, K);
file = char(o.CacheFile);
if isempty(file) && strlength(o.CacheDir) > 0
    file = fullfile(char(o.CacheDir), sprintf('fastfield_basis_%s_%s.mat', char(o.Tag), key));
end
if ~isempty(file) && isfile(file)
    S = load(file);
    if isfield(S, 'key') && strcmp(S.key, key) && isfield(S, 'Ex')
        B = local_in_memory(S); B.file = file; B.cached = true; B.runtime_s = toc(t0);
        return
    end
end
S = local_build(L, segs, K, key);
if ~isempty(file)
    d = fileparts(file); if ~isempty(d) && ~isfolder(d), mkdir(d); end
    save(file, '-struct', 'S', '-v7.3');
end
B = local_in_memory(S); B.file = file; B.cached = false; B.runtime_s = toc(t0);
end


function S = local_build(L, segs, K, key)
g = load(L.gridFile, 'grid_native'); Gn = reshape(double(g.grid_native(:, :, :, 1:3)), [], 3);
nSeg = numel(segs); P = cell(nSeg, 1); col = cell(nSeg, 1);
for s = 1:nSeg
    f = double(segs{s}); P{s} = f(:, 1:3); col{s} = (s - 1) * 100 + f(:, 4);
end
P = vertcat(P{:}); col = vertcat(col{:}); nAll = size(P, 1);
inBox = find(all(P >= min(Gn, [], 1) & P <= max(Gn, [], 1), 2));
E = nan(numel(inBox), 3, K, 'single');
F = []; validPrev = [];
stamps = repmat(struct('subject', '', 'side', ''), K + 1, 1);
stamps(1) = local_stamp(L.gridFile);
templateMax = nan(K, 3);
for k = 1:K
    t = load(L.templateFiles{k}, 'eg_4D'); tpl = reshape(double(t.eg_4D), [], 3) / L.simAmp_mA;   % V/m at 1 mA
    stamps(k + 1) = local_stamp(L.templateFiles{k});
    valid = all(isfinite(tpl), 2);
    assert(nnz(valid) >= 8, 'fastfield_basis:emptyTemplate', 'Template %s has (almost) no finite values.', L.templateFiles{k});
    mag = sqrt(sum(tpl .^ 2, 2)); mag(~valid) = -inf;
    [~, top] = maxk(mag, min(100, nnz(valid))); templateMax(k, :) = mean(Gn(top, :), 1);
    for d = 1:3
        if isempty(F) || ~isequal(valid, validPrev)
            F = scatteredInterpolant(Gn(valid, :), tpl(valid, d), 'linear', 'none'); validPrev = valid;
        else
            F.Values = tpl(valid, d);
        end
        if ~isempty(inBox), E(:, d, k) = single(F(P(inBox, :))); end
    end
end
fin = reshape(all(isfinite(E), 2), [], K);                     % [nBox x K]
keep = any(fin, 2);
rows = inBox(keep); E = E(keep, :, :); fin = fin(keep, :);
[c, ord] = sort(col(rows)); E = E(ord, :, :); fin = fin(ord, :);
E(~isfinite(E)) = 0;
nNode = numel(c);
counts = accumarray(c, 1, [1000 1]); maxN = max([counts; 1]);
first = cumsum([1; counts(1:end-1)]);
pos = (1:nNode)' - first(c) + 1;
idx = repmat(int32(nNode + 1), maxN, 1000);
idx(sub2ind([maxN 1000], pos, c)) = int32(1:nNode)';
S = struct('key', key, 'K', K, 'created', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
    'units', 'V/m at 1 mA per contact (cathodic, case return)', 'segment_order', 'natural', ...
    'Ex', reshape(E(:, 1, :), nNode, K), 'Ey', reshape(E(:, 2, :), nNode, K), 'Ez', reshape(E(:, 3, :), nNode, K), ...
    'finite', fin, 'idx', idx, 'nNodeAll', nAll, 'nNode', nNode, 'templateMax', templateMax);
S.sideStamps = stamps;
if all(fin(:)), S.finite = false(0, K); end
end


function st = local_stamp(file)
% StimFit's side stamp of one library file (sf.io.sideStamp), or empty fields when it carries none.
st = struct('subject', '', 'side', '');
if isempty(whos('-file', file, 'sideStamp')), return, end
s = load(file, 'sideStamp');
st.subject = char(string(s.sideStamp.subject)); st.side = char(string(s.sideStamp.side));
end


function B = local_in_memory(S)
fin = logical(S.finite); rows = zeros(0, 1); nf = zeros(0, S.K);
if ~isempty(fin), rows = find(~all(fin, 2)); nf = double(~fin(rows, :)); end
B = struct('key', S.key, 'K', S.K, 'Ex', double(S.Ex), 'Ey', double(S.Ey), 'Ez', double(S.Ez), ...
    'partialRows', rows, 'partialNotFinite', nf, 'idx', S.idx, 'nNodeAll', S.nNodeAll, 'nNode', S.nNode, ...
    'templateMax', S.templateMax);
B.sideStamps = S.sideStamps;
end


function key = local_key(L, segs, K)
% Format version, simAmp, contact count, library files (name, bytes, modification time) and the
% fibre nodes themselves (a redone normalisation changes them without changing their count).
md = java.security.MessageDigest.getInstance('MD5');
parts = {'fastfield-basis-v3', sprintf('%g', L.simAmp_mA), sprintf('%d', K)};   % v3: templateMax, sideStamps
files = [{L.gridFile}, L.templateFiles];
for i = 1:numel(files)
    d = dir(files{i});
    assert(isscalar(d), 'fastfield_basis:noFile', 'Library file not found: %s', files{i});
    parts{end + 1} = sprintf('%s|%d|%.0f', d.name, d.bytes, d.datenum * 86400); %#ok<AGROW>
end
md.update(uint8(strjoin(parts, ';')));
for s = 1:numel(segs)
    md.update(typecast(reshape(single(segs{s}), [], 1), 'uint8'));
end
bytes = typecast(md.digest(), 'uint8');
key = lower(reshape(dec2hex(bytes, 2)', 1, [])); key = key(1:12);
end
