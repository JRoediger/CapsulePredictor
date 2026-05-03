function capsule_stimtable_gui(StimTable, tableFile, patientDir, numContacts, elmodel)
% CAPSULE_STIMTABLE_GUI  Editable StimTable + Run interface for CapsulePredictor.
%
% Layout: top toolbar with Add Row / Delete Row / Run / Refresh, full-width
% editable uitable below, status label + progress bar at the bottom. Each
% Run iterates over rows whose PredictedProb is NaN, calling
% run_capsule_pipeline. The table is saved after every row.

[~, subjId] = fileparts(patientDir);

fig = uifigure('Name', sprintf('CapsulePredictor — %s [%s]', subjId, elmodel), ...
    'Position', [200 200 1200 600]);
fig.UserData.tableFile  = tableFile;
fig.UserData.patientDir = patientDir;
fig.UserData.numContacts = numContacts;
fig.UserData.cancelRequested = false;

g = uigridlayout(fig, [3 1], 'RowHeight', {40, '1x', 60});

tools = uigridlayout(g, [1 6], 'ColumnWidth', {100, 100, 100, 100, '1x', 110}, ...
    'Padding', [5 5 5 5], 'ColumnSpacing', 5);
tools.Layout.Row = 1;

addBtn  = uibutton(tools, 'Text', 'Add Row',    'ButtonPushedFcn', @(~,~)onAddRow());
delBtn  = uibutton(tools, 'Text', 'Delete Row', 'ButtonPushedFcn', @(~,~)onDeleteRow());
runBtn  = uibutton(tools, 'Text', 'Run',        'ButtonPushedFcn', @(~,~)onRun());
saveBtn = uibutton(tools, 'Text', 'Save',       'ButtonPushedFcn', @(~,~)saveTable()); %#ok<NASGU>
spacer  = uilabel(tools, 'Text', '');             %#ok<NASGU>  % stretches via '1x'
verboseChk = uicheckbox(tools, 'Text', 'Verbose output', 'Value', false, ...
    'Tooltip', 'Show full OSS-DBS console log during Run.');

tbl = uitable(g, 'Data', StimTable, ...
    'ColumnEditable', editableMask(StimTable), ...
    'RowName', 'numbered', ...
    'CellEditCallback', @(s,e)onCellEdit(s,e));
tbl.Layout.Row = 2;
fig.UserData.tbl = tbl;
fig.UserData.runBtn = runBtn;
fig.UserData.addBtn = addBtn;
fig.UserData.delBtn = delBtn;
fig.UserData.verboseChk = verboseChk;

statusGrid = uigridlayout(g, [1 1], 'Padding', [5 5 5 5]);
statusGrid.Layout.Row = 3;
status = uilabel(statusGrid, 'Text', 'Idle. Add rows, then click Run.', ...
    'HorizontalAlignment', 'left');
fig.UserData.status = status;

% --- nested callbacks ---
    function onAddRow()
        T = fig.UserData.tbl.Data;
        newRow = stimtable_create(numContacts);
        % Pre-declare both hemisphere categories so the dropdown shows both.
        defaults = {categorical("right", {'left','right'}), 0, 60, 100};
        contactDefaults = num2cell(zeros(1, numContacts));
        rest = num2cell(nan(1, 13));   % PredictedProb, CI_lower, CI_upper, PLIC_I..PLIC_X
        newRow = [newRow; [defaults, contactDefaults, rest]];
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

    function onCellEdit(~, ~)
        % When the user edits any *input* cell of a row, invalidate any
        % previously computed prediction for that row so it re-runs next time.
        saveTable();
    end

    function onRun()
        T = fig.UserData.tbl.Data;
        if height(T) == 0
            uialert(fig, 'Add at least one row before running.', 'Empty table');
            return
        end

        % Validate.
        [ok, errs, warns] = stimtable_validate(T);
        if ~ok
            uialert(fig, strjoin(errs, newline), 'Validation errors');
            return
        end
        if ~isempty(warns)
            sel = uiconfirm(fig, ...
                ['The following are outside the validated range:'  newline newline ...
                 strjoin(warns, newline) newline newline ...
                 'Continue anyway?'], ...
                'Out-of-range settings', ...
                'Options', {'Cancel','Run anyway'}, 'DefaultOption','Cancel');
            if strcmp(sel, 'Cancel')
                return
            end
        end

        nDone  = sum(~isnan(T.PredictedProb));
        nTotal = height(T);
        if nDone == nTotal
            sel = uiconfirm(fig, ...
                sprintf('All %d row(s) already have predictions.\n\nRecompute all rows?', nTotal), ...
                'Predictions already exist', ...
                'Options', {'Cancel','Recompute all'}, 'DefaultOption','Cancel');
            if strcmp(sel, 'Cancel'); return; end
            toRun = 1:nTotal;
        elseif nDone > 0
            sel = uiconfirm(fig, ...
                sprintf('%d of %d row(s) already have predictions.', nDone, nTotal), ...
                'Predictions already exist', ...
                'Options', {'Cancel','Run only new rows','Recompute all'}, ...
                'DefaultOption','Run only new rows');
            if strcmp(sel, 'Cancel'); return; end
            if strcmp(sel, 'Recompute all')
                toRun = 1:nTotal;
            else
                toRun = find(isnan(T.PredictedProb))';
            end
        else
            toRun = 1:nTotal;
        end

        % Lock UI and start.
        setBusy(true);
        progDlg = uiprogressdlg(fig, ...
            'Title', 'Running CapsulePredictor', ...
            'Message', sprintf('Preparing... (%d row(s) to process)', numel(toRun)), ...
            'Cancelable', 'on', 'Indeterminate', 'off', 'Value', 0);

        % Snapshot the figure population BEFORE the run so we can close any
        % new figures Lead-DBS / OSS-DBS opens during the pipeline. Hiding
        % via DefaultFigureVisible='off' prevents most pop-ups; the post-run
        % cleanup catches anything that bypassed it (Lead-DBS sometimes
        % calls set(fig,'Visible','on') explicitly).
        preFigs       = findall(0, 'Type', 'figure');
        savedDefVis   = get(0, 'DefaultFigureVisible');
        set(0, 'DefaultFigureVisible', 'off');

        try
            options = build_options_for_pam(patientDir);
            % This file is in <toolbox>/src/gui/. Repo root is two levels up.
            repoRoot = fileparts(fileparts(fileparts(mfilename('fullpath'))));
            modelFile = fullfile(repoRoot, 'reference_data', 'trained_model.mat');
            model = load(modelFile);

            verbose = logical(fig.UserData.verboseChk.Value);
            fprintf('\n==================================================================\n');
            fprintf(' CapsulePredictor: starting batch — %d row(s) to process\n', numel(toRun));
            if ~verbose
                fprintf(' (Tick "Verbose output" before Run for full OSS-DBS log.)\n');
            end
            fprintf('==================================================================\n');

            for ii = 1:numel(toRun)
                if progDlg.CancelRequested
                    fig.UserData.status.Text = 'Cancelled by user.';
                    fprintf('\n[Cancelled by user before row %d]\n', toRun(ii));
                    break
                end
                rIdx = toRun(ii);
                progDlg.Value = (ii-1) / numel(toRun);
                rowDesc = sprintf('hemi=%s, amp=%g mA', ...
                    string(T.Hemisphere(rIdx)), T.Amplitude_mA(rIdx));
                progDlg.Message = sprintf( ...
                    'Row %d/%d (%s): simulating OSS-DBS pPAM (~17 min)...', ...
                    rIdx, nTotal, rowDesc);
                fig.UserData.status.Text = sprintf( ...
                    'Running row %d/%d (%s)...', rIdx, nTotal, rowDesc);

                fprintf('\n[Setting %d of %d]  row %d  %s  (label: %s)\n', ...
                    ii, numel(toRun), rIdx, rowDesc, ...
                    sprintf('CapsulePredictor_row_%03d_*', rIdx));

                stimLabel = sprintf('CapsulePredictor_row_%03d_%s', ...
                    rIdx, datestr(now,'yyyymmddHHMMSS'));

                row = T(rIdx, :);
                t0 = tic;
                [prob, lo, up, wPAM] = run_capsule_pipeline( ...
                    row, stimLabel, patientDir, options, model, verbose);
                elapsed = toc(t0);

                T.PredictedProb(rIdx) = prob;
                T.CI_lower(rIdx)      = lo;
                T.CI_upper(rIdx)      = up;
                plicCols = {'PLIC_I','PLIC_II','PLIC_III','PLIC_IV','PLIC_V', ...
                            'PLIC_VI','PLIC_VII','PLIC_VIII','PLIC_IX','PLIC_X'};
                for k = 1:10
                    T.(plicCols{k})(rIdx) = wPAM(k);
                end

                fig.UserData.tbl.Data = T;
                saveTable();   % uses fig.UserData.tbl.Data as ground truth
                summaryMsg = sprintf( ...
                    'Row %d done in %.1f min — P(motor SE) = %.3f, 95%% CI [%.3f, %.3f].', ...
                    rIdx, elapsed/60, prob, lo, up);
                fig.UserData.status.Text = summaryMsg;
                fprintf('   --> %s\n', summaryMsg);
            end

            progDlg.Value = 1;
            progDlg.Message = 'All rows complete.';
            fprintf('\nBatch complete.\n==================================================================\n');
        catch ME
            uialert(fig, sprintf('Pipeline error: %s', ME.message), 'Error');
            fig.UserData.status.Text = ['Error: ', ME.message];
        end
        % Restore the figure-visibility default and close anything that
        % popped up during the run (excluding our own GUI windows).
        set(0, 'DefaultFigureVisible', savedDefVis);
        try
            allFigs = findall(0, 'Type', 'figure');
            newFigs = setdiff(allFigs, preFigs);
            % Never delete our own GUI window or the progress dialog's host.
            ourOwn = [fig];
            try; ourOwn(end+1) = ancestor(progDlg, 'figure'); catch; end %#ok<NOSEMI>
            newFigs = setdiff(newFigs, ourOwn);
            if ~isempty(newFigs)
                fprintf('Closing %d figure(s) opened by OSS-DBS during the run.\n', ...
                    numel(newFigs));
                delete(newFigs);
            end
        catch cleanupErr
            warning('CapsulePredictor:figCleanup', ...
                'Could not auto-close OSS-DBS figures: %s', cleanupErr.message);
        end
        % Belt-and-suspenders final save: covers cancel, error, and any
        % bookkeeping changes the per-row save might have missed.
        saveTable();
        close(progDlg);
        setBusy(false);
    end

    function saveTable()
        StimTable = fig.UserData.tbl.Data; %#ok<NASGU>
        save(tableFile, 'StimTable');
    end

    function setBusy(busy)
        % uitable.Enable accepts only 'on'/'off'/'inactive', so use string
        % literals rather than booleans (uibutton accepts both, table doesn't).
        if busy, state = 'off'; else, state = 'on'; end
        fig.UserData.runBtn.Enable     = state;
        fig.UserData.addBtn.Enable     = state;
        fig.UserData.delBtn.Enable     = state;
        fig.UserData.tbl.Enable        = state;
        fig.UserData.verboseChk.Enable = state;
    end
end

function mask = editableMask(T)
% Editable: stim parameters under user control.
% Locked: PulseWidth_us (pinned to 60us; model not validated otherwise) and
%         all output columns (PredictedProb / CI_lower / CI_upper / PLIC_*).
names = T.Properties.VariableNames;
mask = true(1, numel(names));
mask(ismember(names, {'PulseWidth_us','PredictedProb','CI_lower','CI_upper'})) = false;
mask(startsWith(names, 'PLIC_'))                                = false;
end
