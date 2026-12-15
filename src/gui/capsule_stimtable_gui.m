function capsule_stimtable_gui(StimTable, tableFile, patientDir, numContacts, elmodel)
% CAPSULE_STIMTABLE_GUI  Editable StimTable + Run interface for CapsulePredictor.
%
% Layout
%   row 1  toolbar: Add Row / Delete Row / Run / Save, feature-set dropdown
%          with a runtime hint, Verbose checkbox
%   row 2  scope notice (postoperative reconstructions only, research use); with a StimFit
%          E-field library, a second line on the *_postop models' separate pipeline
%   row 3  editable uitable (schema 2.0, see stimtable_create)
%   row 4  status line | self-test badge (click: details, run or stop the installation self-test)
%
% Feature set: the dropdown is the default for rows added with Add Row; the
% FeatureSet cell of every row stays editable, so one table can hold the
% same stimulation setting evaluated with several feature sets for
% comparison. Run processes every row whose PredictedProb is NaN with the
% row's own feature set and saves the table after each row.
%
% StimFit-facing models (*_postop): offered only when the patient has a usable StimFit
% E-field library for at least one side (stimfit_library_status); a note then says that
% they run a different processing pipeline. Before a run, every *_postop row is checked
% against its hemisphere's library; rows without one are refused with the reason.
%
% Self-test: the first time the GUI opens for a setup (CapsulePredictor version, Lead-DBS commit,
% OSS-DBS environment) that has not been self-tested, it offers once to run the ~10-minute phantom
% self-test in a background MATLAB (capsule_selftest_background). The badge shows its progress and
% then the result: passed / imperfect fit / failed / not run.

[~, subjId] = fileparts(patientDir);
FS   = stimtable_featuresets();
lib  = local_library_status(patientDir, numContacts);    % StimFit library -> *_postop models offered or not
if ~lib.any
    FS = FS(~strcmp({FS.representation}, 'fastfield'));
end
[~, cols] = stimtable_create(numContacts);

fig = uifigure('Name', sprintf('CapsulePredictor %s - %s [%s]', ...
    capsule_version(), subjId, elmodel), ...
    'Position', [200 200 1300 620]);
fig.UserData.tableFile   = tableFile;
fig.UserData.patientDir  = patientDir;
fig.UserData.numContacts = numContacts;
fig.UserData.library     = lib;

g = uigridlayout(fig, [4 1], 'RowHeight', {40, iif(lib.any, 44, 24), '1x', 60});

% --- row 1: toolbar ---------------------------------------------------
tools = uigridlayout(g, [1 8], ...
    'ColumnWidth', {90, 90, 90, 70, 80, 300, '1x', 120}, ...
    'Padding', [5 5 5 5], 'ColumnSpacing', 5);
tools.Layout.Row = 1;

addBtn  = uibutton(tools, 'Text', 'Add Row',    'ButtonPushedFcn', @(~,~)onAddRow());
delBtn  = uibutton(tools, 'Text', 'Delete Row', 'ButtonPushedFcn', @(~,~)onDeleteRow());
runBtn  = uibutton(tools, 'Text', 'Run',        'ButtonPushedFcn', @(~,~)onRun());
saveBtn = uibutton(tools, 'Text', 'Save',       'ButtonPushedFcn', @(~,~)saveTable()); %#ok<NASGU>
uilabel(tools, 'Text', 'Model:', 'HorizontalAlignment', 'right');
fsDrop = uidropdown(tools, 'Items', {FS.label}, 'ItemsData', {FS.key}, ...
    'Value', 'pam', 'ValueChangedFcn', @(~,~)updateHint(), ...
    'Tooltip', ['Model (registry key) for rows added with Add Row. Each row''s ' ...
                'FeatureSet cell can be changed in the table. ' lib.text]);
hintLbl = uilabel(tools, 'Text', '', 'FontAngle', 'italic', ...
    'FontColor', [0.35 0.35 0.35]);
verboseChk = uicheckbox(tools, 'Text', 'Verbose output', 'Value', false, ...
    'Tooltip', 'Show the full OSS-DBS / Lead-DBS console log during Run.');

% --- row 2: scope notice -----------------------------------------------
noticeText = ['Postoperative Lead-DBS reconstructions only: ' ...
    'intraoperative test electrodes are not supported in this release.   ' ...
    'Research use only, not a medical device (DISCLAIMER.md).'];
if lib.any
    noticeText = sprintf('%s\n%s', noticeText, lib.text);
end
notice = uilabel(g, 'Text', noticeText, 'WordWrap', 'on', ...
    'FontColor', [0.55 0.25 0.0], 'HorizontalAlignment', 'left');
notice.Layout.Row = 2;

% --- row 3: table -------------------------------------------------------
tbl = uitable(g, 'Data', StimTable, ...
    'ColumnEditable', editableMask(StimTable, cols), ...
    'RowName', 'numbered', ...
    'CellEditCallback', @(s,e)onCellEdit(s,e));
tbl.Layout.Row = 3;

% --- row 4: status --------------------------------------------------------
statusGrid = uigridlayout(g, [1 2], 'Padding', [5 5 5 5], 'ColumnWidth', {'1x', 420});
statusGrid.Layout.Row = 4;
status = uilabel(statusGrid, 'Text', 'Idle. Add rows, then click Run.', ...
    'HorizontalAlignment', 'left');
stBadge = uibutton(statusGrid, 'Text', 'Self-test: checking...', 'FontWeight', 'bold', ...
    'ButtonPushedFcn', @(~,~)onSelftestBadge(), ...
    'Tooltip', 'Installation self-test on a synthetic patient (no patient data). Click for details.');

fig.UserData.tbl        = tbl;
fig.UserData.runBtn     = runBtn;
fig.UserData.addBtn     = addBtn;
fig.UserData.delBtn     = delBtn;
fig.UserData.fsDrop     = fsDrop;
fig.UserData.verboseChk = verboseChk;
fig.UserData.status     = status;
fig.UserData.stBadge    = stBadge;
fig.UserData.stTimer    = [];
fig.UserData.stSig      = [];
fig.CloseRequestFcn     = @(~,~)onClose();
updateHint();
drawnow;
initSelftest();

% --- nested callbacks -----------------------------------------------------
    function updateHint()
        fs = stimtable_featuresets(fsDrop.Value);
        hintLbl.Text = ['Runtime: ', fs.runtimeHint];
        hintLbl.Tooltip = '';
        if strcmp(fs.representation, 'fastfield')
            hintLbl.Text = sprintf('%s  |  StimFit E-field library: %s', hintLbl.Text, strjoin(lib.sides, ', '));
            hintLbl.Tooltip = lib.text;
        end
    end

    function onAddRow()
        T = fig.UserData.tbl.Data;
        newRow = stimtable_newrow(numContacts, 'right', fsDrop.Value);
        fig.UserData.tbl.Data = [T; newRow];
        saveTable();
    end

    function onDeleteRow()
        sel = fig.UserData.tbl.Selection;
        if isempty(sel)
            uialert(fig, 'Select a row to delete.', 'No selection');
            return
        end
        rows = unique(sel(:,1));
        T = fig.UserData.tbl.Data;
        T(rows, :) = [];
        fig.UserData.tbl.Data = T;
        saveTable();
    end

    function onCellEdit(~, evt)
        % Editing an input cell invalidates the row's prediction so that the
        % next Run recomputes it with the new inputs / feature set.
        T = fig.UserData.tbl.Data;
        r = evt.Indices(1);
        name = T.Properties.VariableNames{evt.Indices(2)};
        if ismember(name, cols.input) && ~ismissing(T.Timestamp(r))
            T = stimtable_resetrow(T, r);
            fig.UserData.tbl.Data = T;
        elseif strcmp(name, 'FeatureSet')
            T = stimtable_resetrow(T, r);
            fig.UserData.tbl.Data = T;
        end
        saveTable();
    end

    function onRun()
        T = fig.UserData.tbl.Data;
        bg = capsule_selftest_background('status');
        if bg.running
            sel = uiconfirm(fig, sprintf(['The installation self-test is still running in the background ' ...
                '(%s).\n\nRunning predictions now works, but both take longer while they share the computer.'], ...
                bg.progress.text), 'Self-test running', ...
                'Options', {'Run anyway', 'Cancel'}, 'DefaultOption', 'Cancel');
            if strcmp(sel, 'Cancel'), return, end
        end
        if height(T) == 0
            uialert(fig, 'Add at least one row before running.', 'Empty table');
            return
        end

        [ok, errs, warns] = stimtable_validate(T);
        if ~ok
            uialert(fig, strjoin(errs, newline), 'Validation errors');
            return
        end
        if ~isempty(warns)
            sel = uiconfirm(fig, ...
                ['The following settings are outside the trained regime ' ...
                 '(predictions are extrapolations):' newline newline ...
                 strjoin(warns, newline) newline newline 'Continue anyway?'], ...
                'Out-of-range settings', ...
                'Options', {'Cancel','Run anyway'}, 'DefaultOption', 'Cancel');
            if strcmp(sel, 'Cancel'), return, end
        end

        % A row is "done" once it carries a Timestamp: a declined row (e.g.
        % distance with two cathodes) has NaN outputs but must not re-run.
        isDone = ~ismissing(T.Timestamp);
        nDone  = sum(isDone);
        nTotal = height(T);
        if nDone == nTotal
            sel = uiconfirm(fig, ...
                sprintf('All %d row(s) already have predictions.\n\nRecompute all rows?', nTotal), ...
                'Predictions already exist', ...
                'Options', {'Cancel','Recompute all'}, 'DefaultOption', 'Cancel');
            if strcmp(sel, 'Cancel'), return, end
            toRun = 1:nTotal;
        elseif nDone > 0
            sel = uiconfirm(fig, ...
                sprintf('%d of %d row(s) already have predictions.', nDone, nTotal), ...
                'Predictions already exist', ...
                'Options', {'Cancel','Run only new rows','Recompute all'}, ...
                'DefaultOption', 'Run only new rows');
            if strcmp(sel, 'Cancel'), return, end
            if strcmp(sel, 'Recompute all')
                toRun = 1:nTotal;
            else
                toRun = find(~isDone)';
            end
        else
            toRun = 1:nTotal;
        end

        % *_postop rows need a usable StimFit E-field library for their hemisphere
        libErr = {};
        for r = toRun(:)'
            fsr = stimtable_featuresets(char(T.FeatureSet(r)));
            side = char(T.Hemisphere(r));
            if strcmp(fsr.representation, 'fastfield') && ~fig.UserData.library.(side).available
                libErr{end + 1} = sprintf('Row %d (%s, %s side): %s.', r, fsr.key, side, ...
                    fig.UserData.library.(side).reason); %#ok<AGROW>
            end
        end
        if ~isempty(libErr)
            uialert(fig, sprintf(['These rows use a StimFit-facing model, but StimFit''s E-field library ' ...
                'cannot be used for their hemisphere:\n\n%s\n\nRun StimFit''s e-field generation for this ' ...
                'patient, or choose another model.'], strjoin(libErr, newline)), 'StimFit library missing');
            return
        end

        setBusy(true);
        progDlg = uiprogressdlg(fig, 'Title', 'Running CapsulePredictor', ...
            'Message', sprintf('Preparing... (%d row(s) to process)', numel(toRun)), ...
            'Cancelable', 'on', 'Indeterminate', 'off', 'Value', 0);

        % Snapshot the figure population so figures Lead-DBS / OSS-DBS open
        % during the run can be closed afterwards.
        preFigs     = findall(0, 'Type', 'figure');
        savedDefVis = get(0, 'DefaultFigureVisible');
        set(0, 'DefaultFigureVisible', 'off');

        ctxBySide = struct('left', [], 'right', []);
        try
            verbose = logical(fig.UserData.verboseChk.Value);
            fprintf('\n==================================================================\n');
            fprintf(' CapsulePredictor %s: starting batch - %d row(s) to process\n', ...
                capsule_version(), numel(toRun));
            if ~verbose
                fprintf(' (Tick "Verbose output" before Run for the full OSS-DBS log.)\n');
            end
            fprintf('==================================================================\n');

            for ii = 1:numel(toRun)
                if progDlg.CancelRequested
                    fig.UserData.status.Text = 'Cancelled by user.';
                    fprintf('\n[Cancelled by user before row %d]\n', toRun(ii));
                    break
                end
                rIdx  = toRun(ii);
                fsKey = char(T.FeatureSet(rIdx));
                fs    = stimtable_featuresets(fsKey);
                side  = char(T.Hemisphere(rIdx));
                rowDesc = sprintf('hemi=%s, amp=%g mA, %s', side, T.Amplitude_mA(rIdx), fsKey);

                progDlg.Value   = (ii-1) / numel(toRun);
                progDlg.Message = sprintf('Row %d/%d (%s)\n%s\nExpected: %s', ...
                    rIdx, nTotal, rowDesc, fs.label, fs.runtimeHint);
                fig.UserData.status.Text = sprintf('Running row %d/%d (%s)...', rIdx, nTotal, rowDesc);

                stimLabel = sprintf('CapsulePredictor_%s_row_%03d_%s', fsKey, rIdx, ...
                    char(datetime('now', 'Format', 'yyyyMMddHHmmss')));
                fprintf('\n[Setting %d of %d]  row %d  %s  (label: %s)\n', ...
                    ii, numel(toRun), rIdx, rowDesc, stimLabel);

                t0 = tic;
                [prob, lo, up, feat, info] = run_capsule_pipeline( ...
                    T(rIdx, :), stimLabel, patientDir, fsKey, [], ctxBySide.(side), verbose);
                elapsed = toc(t0);
                ctxBySide.(side) = info.ctx;

                T.PredictedProb(rIdx) = prob;
                T.CI_lower(rIdx)      = lo;
                T.CI_upper(rIdx)      = up;
                for k = 1:10
                    T.(cols.plic{k})(rIdx) = feat(k);
                end
                for p = cols.provenance
                    T.(p{1})(rIdx) = info.(p{1});
                end

                fig.UserData.tbl.Data = T;
                saveTable();
                if info.notApplicable
                    summaryMsg = sprintf( ...
                        'Row %d (%s): not applicable, outputs left NaN (%s).', ...
                        rIdx, fsKey, info.reason);
                else
                    summaryMsg = sprintf( ...
                        'Row %d (%s) done in %.1f min - P(motor contraction) = %.3f, 95%% CI [%.3f, %.3f].', ...
                        rIdx, fsKey, elapsed/60, prob, lo, up);
                end
                fig.UserData.status.Text = summaryMsg;
                fprintf('   --> %s\n', summaryMsg);
            end

            progDlg.Value   = 1;
            progDlg.Message = 'All rows complete.';
            fprintf('\nBatch complete.\n==================================================================\n');
        catch ME
            uialert(fig, sprintf('Pipeline error: %s', ME.message), 'Error');
            fig.UserData.status.Text = ['Error: ', ME.message];
        end

        set(0, 'DefaultFigureVisible', savedDefVis);
        try
            newFigs = setdiff(findall(0, 'Type', 'figure'), preFigs);
            ourOwn  = fig;
            try
                ourOwn(end+1) = ancestor(progDlg, 'figure');
            catch
            end
            newFigs = setdiff(newFigs, ourOwn);
            if ~isempty(newFigs)
                fprintf('Closing %d figure(s) opened by OSS-DBS during the run.\n', numel(newFigs));
                delete(newFigs);
            end
        catch cleanupErr
            warning('CapsulePredictor:figCleanup', ...
                'Could not auto-close OSS-DBS figures: %s', cleanupErr.message);
        end
        saveTable();   % covers cancel, error and partial batches
        close(progDlg);
        setBusy(false);
    end

    % --- self-test badge -------------------------------------------------
    function initSelftest()
        try
            fig.UserData.stSig = capsule_selftest_state('signature');
            s = refreshBadge();
        catch ME
            stBadge.Text = 'Self-test: status unavailable';
            stBadge.Tooltip = ME.message;
            return
        end
        if strcmp(s.status, 'running')
            startPolling();
        elseif any(strcmp(s.status, {'never', 'outdated', 'stopped'})) && ...
                ~capsule_selftest_state('asked', fig.UserData.stSig)
            capsule_selftest_state('markAsked', fig.UserData.stSig);
            why = 'CapsulePredictor has not been self-tested on this computer yet.';
            if strcmp(s.status, 'outdated'), why = 'CapsulePredictor, Lead-DBS or the OSS-DBS environment changed since the last self-test.'; end
            sel = uiconfirm(fig, sprintf(['%s\n\nThe self-test runs every feature set end to end on a synthetic ' ...
                'patient and compares the results with reference values. It takes about 10 minutes in a ' ...
                'separate MATLAB process: you can keep working ' ...
                'here meanwhile. The badge at the bottom right shows its progress and result.'], why), ...
                'Installation self-test', 'Options', {'Run in background', 'Not now'}, ...
                'DefaultOption', 'Run in background', 'CancelOption', 'Not now');
            if strcmp(sel, 'Run in background')
                startSelftest();
            end
        end
    end

    function s = refreshBadge()
        s = capsule_selftest_state('get', fig.UserData.stSig);
        stBadge.Text = s.label;
        stBadge.FontColor = s.color;
        stBadge.Tooltip = [s.detail, newline, newline, 'Click for details.'];
    end

    function startSelftest()
        try
            stBadge.Text = 'Self-test: starting...';
            drawnow;
            capsule_selftest_background('start');
            startPolling();
            refreshBadge();
        catch ME
            uialert(fig, sprintf(['The background self-test could not be started:\n%s\n\nYou can run it in ' ...
                'MATLAB instead: capsulePredictor_selftest(''full'')'], ME.message), 'Self-test');
            refreshBadge();
        end
    end

    function startPolling()
        stopPolling();
        fig.UserData.stTimer = timer('ExecutionMode', 'fixedSpacing', 'Period', 3, ...
            'BusyMode', 'drop', 'TimerFcn', @(~,~)onPoll(), 'Name', 'CapsulePredictorSelftestPoll');
        start(fig.UserData.stTimer);
    end

    function stopPolling()
        t = fig.UserData.stTimer;
        if ~isempty(t) && isvalid(t)
            stop(t); delete(t);
        end
        fig.UserData.stTimer = [];
    end

    function onPoll()
        if ~isvalid(fig), return, end
        try
            s = refreshBadge();
        catch
            return
        end
        if ~strcmp(s.status, 'running')
            stopPolling();
            switch s.status
                case 'passed'
                    fig.UserData.status.Text = 'Self-test passed: this installation reproduces the reference results.';
                case {'imperfect', 'unreferenced', 'failed', 'stopped'}
                    uialert(fig, s.detail, s.label, 'Icon', iif(strcmp(s.status, 'failed'), 'error', 'warning'));
            end
        end
    end

    function onSelftestBadge()
        s = refreshBadge();
        if strcmp(s.status, 'running')
            sel = uiconfirm(fig, s.detail, 'Self-test running', ...
                'Options', {'Keep running', 'Stop the self-test'}, 'DefaultOption', 'Keep running', ...
                'CancelOption', 'Keep running');
            if strcmp(sel, 'Stop the self-test')
                capsule_selftest_background('stop');
                refreshBadge();
            end
        else
            sel = uiconfirm(fig, s.detail, s.label, ...
                'Options', {'Run self-test now', 'Close'}, 'DefaultOption', 'Close', 'CancelOption', 'Close');
            if strcmp(sel, 'Run self-test now')
                startSelftest();
            end
        end
    end

    function onClose()
        % The background self-test keeps running when the window closes; its result is shown next time.
        stopPolling();
        delete(fig);
    end

    function saveTable()
        StimTable = fig.UserData.tbl.Data;
        save(tableFile, 'StimTable');
    end

    function setBusy(busy)
        if busy, state = 'off'; else, state = 'on'; end
        fig.UserData.runBtn.Enable     = state;
        fig.UserData.addBtn.Enable     = state;
        fig.UserData.delBtn.Enable     = state;
        fig.UserData.tbl.Enable        = state;
        fig.UserData.fsDrop.Enable     = state;
        fig.UserData.verboseChk.Enable = state;
    end
end


function mask = editableMask(T, cols)
% Editable: the stimulation inputs and the per-row FeatureSet. Locked:
% PulseWidth_us (model trained at 60 us only), outputs and provenance.
names = T.Properties.VariableNames;
mask  = ismember(names, cols.input) & ~strcmp(names, 'PulseWidth_us');
end


function lib = local_library_status(patientDir, numContacts)
% stimfit_library_status, but never in the way of opening the GUI: an unexpected error only means
% the *_postop models are not offered (the reason is kept for the row check and the tooltip).
try
    lib = stimfit_library_status(patientDir, numContacts);
catch ME
    e = struct('available', false, 'reason', ['the StimFit library check failed: ' ME.message], ...
        'layout', 'none', 'modelId', '', 'dir', '', 'date', '', 'stamped', false);
    lib = struct('right', e, 'left', e, 'sides', {{}}, 'any', false, ...
        'text', ['StimFit library check failed (' ME.message '): the *_postop models are not offered.']);
end
end


function out = iif(cond, a, b)
if cond, out = a; else, out = b; end
end
