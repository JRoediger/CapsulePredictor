function chk = fastfield_library_check(B, ctx, patientDir)
% FASTFIELD_LIBRARY_CHECK  Does a StimFit E-field library belong to this patient, this side and the
% CURRENT electrode reconstruction? Run on the fibre basis (fastfield_basis), which records where each
% template's field is strongest and StimFit's side stamps.
%
%   chk = fastfield_library_check(B, ctx, patientDir)
%
%   B      fibre basis: K, templateMax [K x 3] (centroid of each template's 100 strongest grid points,
%          native mm), sideStamps (struct array, grid then templates; empty fields when unstamped)
%   ctx    patient context (prepare_patient_context): side, sideIdx, reco
%   chk    ok, message, stamps ('ok' | 'none' | 'mismatch'), coords ('scrf' | 'native' | '' when the
%          context has no reconstruction), dOwn / dNext [1 x K] mm from each template's maximum to its
%          own contact and to the nearest other contact
%
% Side stamps: StimFit writes the patient folder name and the side into the grid and every template
% (sf.io.sideStamp, since 2026-10, after a left/right swap went unnoticed). Any stamp naming another
% patient or side fails the check; an unstamped (older) library passes this part.
%
% Geometry: a monopolar template is strongest at its own contact. Every template's maximum must lie
% within 0.5 mm of its contact of the current reconstruction (reco.scrf, the brain-shift-corrected
% contacts StimFit simulates at; reco.native when there is no scrf) and nearer to it than to any other
% contact. Valid libraries measured 0.01-0.15 mm (next contact >= 0.99 mm; 22 hemispheres, 2026-12-15).
% A library computed before the electrode was re-localised fails here. File dates cannot tell: Lead-DBS
% re-saves reconstructions without moving the electrode. Without a reconstruction in the context
% (synthetic libraries in the unit tests) the geometric part is skipped.
TOL_MM = 0.5;
chk = struct('ok', true, 'message', '', 'stamps', 'none', 'coords', '', 'dOwn', [], 'dNext', []);

% --- side stamps -------------------------------------------------------------------------
[~, subj] = fileparts(strip(char(patientDir), 'right', filesep));
if isfield(B, 'sideStamps') && ~isempty(B.sideStamps)
    st = B.sideStamps;
    has = ~cellfun(@isempty, {st.side});
    if any(has)
        bad = has & (~strcmpi({st.side}, ctx.side) | ~strcmp({st.subject}, subj));
        if any(bad)
            chk.ok = false; chk.stamps = 'mismatch';
            chk.message = sprintf(['The StimFit E-field library used for the %s side of %s carries side stamps of ' ...
                'another patient or side (%s). Check the StimFit folder of this patient.'], ctx.side, subj, ...
                strjoin(unique(strcat({st(bad).subject}, '/', {st(bad).side})), ', '));
            return
        end
        chk.stamps = 'ok';
    end
end

% --- geometry against the current reconstruction ----------------------------------------
if ~isfield(ctx, 'reco') || isempty(ctx.reco) || ~isfield(B, 'templateMax') || isempty(B.templateMax)
    return
end
C = [];
for space = {'scrf', 'native'}
    if isfield(ctx.reco, space{1}) && isfield(ctx.reco.(space{1}), 'coords_mm') && ...
            numel(ctx.reco.(space{1}).coords_mm) >= ctx.sideIdx && ~isempty(ctx.reco.(space{1}).coords_mm{ctx.sideIdx})
        C = ctx.reco.(space{1}).coords_mm{ctx.sideIdx}; chk.coords = space{1};
        break
    end
end
if isempty(C) || size(C, 1) < B.K
    chk.coords = '';
    return
end
chk.dOwn = nan(1, B.K); chk.dNext = nan(1, B.K);
for k = 1:B.K
    d = sqrt(sum((C - B.templateMax(k, :)) .^ 2, 2));
    chk.dOwn(k) = d(k); d(k) = inf; chk.dNext(k) = min(d);
end
bad = ~(chk.dOwn <= TOL_MM & chk.dOwn < chk.dNext);
if any(bad)
    chk.ok = false;
    chk.message = sprintf(['The StimFit E-field library of the %s side does not match the current electrode ' ...
        'reconstruction of %s: the field maximum of template(s) %s lies %s mm from its contact (tolerance %.1f mm). ' ...
        'The electrode was probably re-localised after StimFit computed the library; rerun StimFit''s e-field ' ...
        'generation for this patient.'], ctx.side, subj, strjoin(arrayfun(@(k) sprintf('c%d', k), find(bad), ...
        'UniformOutput', false), ', '), strjoin(arrayfun(@(v) sprintf('%.2f', v), chk.dOwn(bad), 'UniformOutput', false), ', '), TOL_MM);
end
end
