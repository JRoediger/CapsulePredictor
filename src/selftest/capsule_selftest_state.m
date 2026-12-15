function out = capsule_selftest_state(action, varargin)
% CAPSULE_SELFTEST_STATE  Whether this installation has passed the default self-test, for the GUI badge.
%
%   s   = capsule_selftest_state('get')            current state (see below)
%   s   = capsule_selftest_state('get', sig)       same, with a precomputed signature
%   sig = capsule_selftest_state('signature')      what a pass is valid for
%   capsule_selftest_state('record', result)       store a finished self-test (capsulePredictor_selftest)
%   tf  = capsule_selftest_state('asked', sig)     has the GUI already offered the test for this setup?
%   capsule_selftest_state('markAsked', sig)
%   d   = capsule_selftest_state('dir')            <prefdir>/CapsulePredictor_selftest
%   capsule_selftest_state('reset')                forget results and the 'asked' flag (first-run state again);
%                                                  refused while a background self-test is running
%
% A pass is valid for one setup: CapsulePredictor version, Lead-DBS commit and OSS-DBS environment
% version. After an update of any of the three the state becomes 'outdated' and the GUI offers the
% test again.
%
% s.status  'never' | 'running' | 'passed' | 'imperfect' | 'unreferenced' | 'failed' | 'outdated' | 'stopped'
% s.label   short text for the GUI badge, s.detail longer text, s.color RGB
% s.last    the stored record (or []), s.progress (running only, capsule_selftest_progress)

switch action
    case 'dir'
        out = stateDir();
    case 'signature'
        out = signature();
    case 'record'
        res = varargin{1};
        rec.verdict   = res.verdict;
        rec.ok        = res.ok;
        rec.date      = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm'));
        rec.finished  = posixtime(datetime('now'));
        rec.signature = signature();
        rec.summary   = res.summary;
        rec.checks    = table2struct(res.checks);
        capsule_selftest_json('write', fullfile(stateDir(), 'last_result.json'), rec);
        out = rec;
    case 'asked'
        a = capsule_selftest_json('read', fullfile(stateDir(), 'asked.json'));
        out = ~isempty(a) && sameSetup(a, varargin{1});
    case 'markAsked'
        capsule_selftest_json('write', fullfile(stateDir(), 'asked.json'), varargin{1});
        out = true;
    case 'get'
        if nargin >= 2, sig = varargin{1}; else, sig = signature(); end
        out = getState(sig);
    case 'reset'
        bg = capsule_selftest_background('status');
        assert(~bg.running, 'capsule_selftest_state:running', ...
            'A background self-test is running; stop it first: capsule_selftest_background(''stop'')');
        for f = {'last_result.json', 'asked.json', 'status.json', 'stop.flag'}
            ff = fullfile(stateDir(), f{1});
            if isfile(ff), delete(ff); end
        end
        out = true;
    otherwise
        error('capsule_selftest_state:action', 'Unknown action ''%s''.', action);
end
end

% ---------------------------------------------------------------------------
function d = stateDir()
d = fullfile(prefdir, 'CapsulePredictor_selftest');
if ~isfolder(d), mkdir(d); end
end

function sig = signature()
sig = struct('version', capsule_version(), 'leaddbs_commit', '', 'env_version', '');
try
    info = capsule_env_info();
    sig.leaddbs_commit = info.LeadDBSCommit;
    sig.env_version    = info.EnvVersion;
catch
end
end

function tf = sameSetup(a, b)
tf = strcmp(a.version, b.version) && strcmp(a.leaddbs_commit, b.leaddbs_commit) && strcmp(a.env_version, b.env_version);
end

function s = getState(sig)
s = struct('status', 'never', 'label', 'Self-test: not run yet', ...
    'detail', 'This installation has not been self-tested yet.', ...
    'color', [0.45 0.45 0.45], 'last', [], 'progress', []);
bg = capsule_selftest_background('status');
if bg.running
    s.status = 'running'; s.progress = bg.progress;
    s.label  = ['Self-test running: ', bg.progress.text];
    s.detail = sprintf(['The installation self-test is running in a separate MATLAB process on a synthetic ' ...
        'patient (no patient data).\n\n%s'], bg.progress.text);
    s.color  = [0.10 0.35 0.75];
    return
end
last = capsule_selftest_json('read', fullfile(stateDir(), 'last_result.json'));
s.last = last;
% a background run that ended without a result, newer than the stored record
stoppedRun = any(strcmp(bg.state, {'died', 'cancelled', 'error'})) && ...
    (isempty(last) || ~isfield(last, 'finished') || bg.status.launched > last.finished);
if stoppedRun
    s.status = 'stopped'; s.label = 'Self-test: stopped before the end';
    why = bg.state;
    if isfield(bg.status, 'error'), why = sprintf('%s: %s', why, bg.status.error); end
    s.detail = sprintf('The last self-test did not finish (%s).\nLog: %s', why, bg.logFile);
    s.color  = [0.75 0.45 0.0];
    return
end
if isempty(last)
    return
end
when = last.date;
if ~sameSetup(last.signature, sig)
    s.status = 'outdated'; s.label = 'Self-test: not run for this version';
    s.detail = sprintf(['The last self-test (%s, %s) was for a different setup:\n' ...
        'CapsulePredictor %s, Lead-DBS %s, environment %s.\nNow: CapsulePredictor %s, Lead-DBS %s, environment %s.'], ...
        when, last.verdict, last.signature.version, shortSha(last.signature.leaddbs_commit), last.signature.env_version, ...
        sig.version, shortSha(sig.leaddbs_commit), sig.env_version);
    s.color = [0.75 0.45 0.0];
    return
end
switch last.verdict
    case 'passed'
        s.status = 'passed';    s.label = sprintf('Self-test passed (%s)', when(1:10));       s.color = [0.10 0.50 0.15];
    case 'imperfect'
        s.status = 'imperfect'; s.label = sprintf('Self-test: imperfect fit (%s)', when(1:10)); s.color = [0.80 0.50 0.0];
    case 'unreferenced'
        s.status = 'unreferenced'; s.label = sprintf('Self-test ran, no reference values (%s)', when(1:10)); s.color = [0.80 0.50 0.0];
    otherwise
        s.status = 'failed';    s.label = sprintf('Self-test FAILED (%s)', when(1:10));        s.color = [0.75 0.10 0.10];
end
s.detail = sprintf('%s\n\n%s', last.summary, checksText(last.checks));
end

function t = checksText(checks)
t = '';
if isempty(checks), return, end
for i = 1:numel(checks)
    t = sprintf('%s[%s] %s  %s\n', t, upper(checks(i).status), checks(i).name, checks(i).detail);
end
end

function s = shortSha(x)
s = x(1:min(9, numel(x)));
if isempty(s), s = '?'; end
end
