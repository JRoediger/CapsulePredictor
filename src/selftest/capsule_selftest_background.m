function out = capsule_selftest_background(action)
% CAPSULE_SELFTEST_BACKGROUND  Run the default self-test in a separate MATLAB process so the GUI stays
% usable, and report its progress.
%
%   info = capsule_selftest_background('start')    launch (no-op if one is already running)
%   st   = capsule_selftest_background('status')   .running, .state, .progress, .status (raw record), .logFile
%   capsule_selftest_background('stop')            stop the background test
%
% The child process is MATLAB itself (`matlab -batch`), started with this session's MATLAB path, so it
% sees the same Lead-DBS, SPM and CapsulePredictor. No toolbox is needed. Files live in
% <prefdir>/CapsulePredictor_selftest: status.json (progress, written by capsulePredictor_selftest),
% child.log (console output), matlabpath.txt, stop.flag.
%
% A network-licensed MATLAB uses one more licence while the test runs. If the child cannot start, the
% status turns to 'died' after the start-up allowance and the log explains why.

d = capsule_selftest_state('dir');
f.status = fullfile(d, 'status.json');
f.log    = fullfile(d, 'child.log');
f.path   = fullfile(d, 'matlabpath.txt');
f.stop   = fullfile(d, 'stop.flag');

switch action
    case 'start'
        st = readStatus(f);
        if st.running
            out = st;
            return
        end
        if isfile(f.stop), delete(f.stop); end
        % Create the shared merged PLIC connectome now, before two processes could race to write it.
        ensure_connectome_installed();
        create_merged_tract_connectome({'I','II','III','IV','V','VI','VII','VIII','IX','X'}, 'full_merged');

        plan = capsule_selftest_plan();
        now_ = posixtime(datetime('now'));
        status.state    = 'starting';
        status.launched = now_;
        status.updated  = now_;
        status.pid      = [];
        status.steps    = struct('name', 'start MATLAB', 'expected_s', plan.seconds.startup, ...
                                 'status', 'running', 'started', now_, 'seconds', [], 'detail', '');
        capsule_selftest_json('write', f.status, status);
        fid = fopen(f.path, 'w'); fprintf(fid, '%s', path); fclose(fid);

        cmd = sprintf('path(fileread(''%s'')); capsule_selftest_child(''%s'')', q(f.path), q(d));
        exe = fullfile(matlabroot, 'bin', 'matlab');
        if ispc
            sysCmd = sprintf('start "CapsulePredictor self-test" /MIN "%s.exe" -batch "%s" -logfile "%s"', exe, cmd, f.log);
        else
            sysCmd = sprintf('"%s" -batch "%s" > "%s" 2>&1 &', exe, cmd, f.log);
        end
        [rc, msg] = system(sysCmd);
        if rc ~= 0
            status.state = 'died';
            status.steps(1).status = 'fail'; status.steps(1).detail = strtrim(msg);
            capsule_selftest_json('write', f.status, status);
            error('capsule_selftest_background:start', 'Could not start a background MATLAB: %s', msg);
        end
        out = readStatus(f);

    case 'status'
        out = readStatus(f);

    case 'stop'
        st = readStatus(f);
        fid = fopen(f.stop, 'w'); fclose(fid);          % the test also checks this between steps
        if st.running && ~isempty(st.status.pid)
            killTree(st.status.pid);
        end
        if ~isempty(st.status)
            s = st.status;
            s.state = 'cancelled'; s.updated = posixtime(datetime('now'));
            for i = 1:numel(s.steps)
                if any(strcmp(s.steps(i).status, {'running', 'pending'})), s.steps(i).status = 'cancelled'; end
            end
            capsule_selftest_json('write', f.status, s);
        end
        out = readStatus(f);

    otherwise
        error('capsule_selftest_background:action', 'Unknown action ''%s''.', action);
end
end

% ---------------------------------------------------------------------------
function st = readStatus(f)
st = struct('running', false, 'state', 'none', 'progress', [], 'status', [], 'logFile', f.log);
s = capsule_selftest_json('read', f.status);
if isempty(s), return, end
if isstruct(s.steps) && ~isfield(s.steps, 'started'), [s.steps.started] = deal([]); end
st.status = s;
st.state  = s.state;
if any(strcmp(s.state, {'starting', 'running'}))
    now_ = posixtime(datetime('now'));
    plan = capsule_selftest_plan();
    if ~isempty(s.pid)
        alive = isAlive(s.pid);
    else
        alive = (now_ - s.launched) < 4 * plan.seconds.startup;   % child has not reported its PID yet
    end
    if alive
        st.running = true;
        st.progress = capsule_selftest_progress(s, now_);
    else
        st.state = 'died';
    end
end
end

function tf = isAlive(pid)
if ispc
    [~, out] = system(sprintf('tasklist /FI "PID eq %d" /NH', pid));
    tf = contains(out, sprintf(' %d ', pid));
else
    tf = system(sprintf('kill -0 %d 2>/dev/null', pid)) == 0;
end
end

function killTree(pid)
if ispc
    system(sprintf('taskkill /PID %d /T /F >NUL 2>&1', pid));
else
    % whole tree: MATLAB -> sh -> python (OSS-DBS) -> NEURON workers
    system(sprintf('sh -c ''kt(){ for c in $(pgrep -P $1); do kt $c; done; kill -TERM $1 2>/dev/null; }; kt %d''', pid));
end
end

function s = q(p)
s = strrep(p, '''', '''''');   % MATLAB single-quote escaping inside the -batch command
end
