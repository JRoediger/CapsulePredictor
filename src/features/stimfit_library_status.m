function A = stimfit_library_status(patientDir, numContacts)
% STIMFIT_LIBRARY_STATUS  Which hemispheres of a patient have a usable StimFit E-field library: decides
% whether the GUI offers the StimFit-facing *_postop models and checks rows before a run.
%
%   A = stimfit_library_status(patientDir)
%   A = stimfit_library_status(patientDir, numContacts)
%
%   A.right, A.left  available  true when the side's library can be used
%                    reason     why not (empty when available)
%                    layout     'refactored' | 'legacy' | 'none' (stimfit_library_paths)
%                    modelId    StimFit model id of the library (refactored layout)
%                    dir        folder of the templates
%                    date       newest template file, yyyy-mm-dd
%                    stamped    every library file carries StimFit's side stamp
%   A.sides          cellstr of the available sides
%   A.any            true if at least one side is available
%   A.text           one sentence for the GUI
%
% The checks here are the cheap ones, done when a patient is opened:
%   * a complete set of files for the SPM e-model (grid + one template per contact);
%   * exactly one StimFit model id holding it (several is ambiguous: not offered, reason given);
%   * StimFit's side stamps (sf.io.sideStamp, in the grid and template files since 2026-10) name this
%     patient folder and this side. A library without stamps (older StimFit) is accepted.
% The geometric check -- every template's field maximum on its own contact of the current
% reconstruction -- needs the templates themselves and runs when the fibre basis is built
% (fastfield_reference_fiber_max).

if nargin < 2, numContacts = []; end
[~, subj] = fileparts(strip(char(patientDir), 'right', filesep));
A = struct();
sides = {'right', 'left'};
for si = 1:2
    s = sides{si};
    e = struct('available', false, 'reason', '', 'layout', 'none', 'modelId', '', 'dir', '', ...
        'date', '', 'stamped', false);
    try
        L = stimfit_library_paths(patientDir, s, 'spm', numContacts);
    catch ME
        if strcmp(ME.identifier, 'stimfit_library_paths:ambiguous')
            e.reason = ME.message;
            A.(s) = e;
            continue
        end
        rethrow(ME);
    end
    e.layout = L.layout; e.modelId = L.modelId; e.dir = L.dir;
    if ~L.complete
        if strcmp(L.layout, 'none')
            e.reason = sprintf('no StimFit E-field library for the %s side', s);
        else
            e.reason = sprintf('the StimFit E-field library of the %s side is incomplete (%d file(s) missing)', ...
                s, numel(L.missing));
        end
        A.(s) = e;
        continue
    end
    files = [{L.gridFile}, L.templateFiles];
    nStamped = 0; bad = {};
    for f = 1:numel(files)
        if isempty(whos('-file', files{f}, 'sideStamp')), continue, end
        st = load(files{f}, 'sideStamp'); st = st.sideStamp;
        nStamped = nStamped + 1;
        if ~strcmpi(char(string(st.side)), s) || ~strcmp(char(string(st.subject)), subj)
            [~, nm, ext] = fileparts(files{f}); bad{end + 1} = [nm, ext]; %#ok<AGROW>
        end
    end
    if ~isempty(bad)
        e.reason = sprintf('the StimFit side stamps of the %s side name another patient or side (%s)', ...
            s, strjoin(bad, ', '));
        A.(s) = e;
        continue
    end
    e.stamped = nStamped == numel(files);
    t = zeros(1, numel(L.templateFiles));
    for f = 1:numel(L.templateFiles), d = dir(L.templateFiles{f}); t(f) = d.datenum; end
    e.date = datestr(max(t), 'yyyy-mm-dd');
    e.available = true;
    A.(s) = e;
end
A.sides = sides(cellfun(@(s) A.(s).available, sides));
A.any = ~isempty(A.sides);
if ~A.any
    A.text = 'No StimFit E-field library for this patient: the StimFit-facing *_postop models are not offered.';
else
    if numel(A.sides) == 2
        where = 'both sides';
    else
        where = sprintf('%s side only', A.sides{1});
    end
    A.text = sprintf(['StimFit E-field library found (%s). The *_postop models use a different processing ' ...
        'pipeline: their features come from StimFit''s E-field library, not from CapsulePredictor''s own ' ...
        'simulation, and they were trained on postoperative patients only (not part of the published models).'], where);
end
end
