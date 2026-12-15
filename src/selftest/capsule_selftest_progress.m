function p = capsule_selftest_progress(status, nowPosix)
% CAPSULE_SELFTEST_PROGRESS  Percent complete and time left of a running self-test, from its status
% record (see capsulePredictor_selftest 'StatusFile').
%
%   p = capsule_selftest_progress(status)
%   p = capsule_selftest_progress(status, nowPosix)       (tests: fixed clock)
%
% status.steps: struct array with fields name, expected_s, status ('pending' | 'running' | 'pass' |
% 'warn' | 'fail' | 'skip' | 'cancelled'), started (posix s, running step) and seconds (finished steps).
%
% p.percent      0..100 (never 100 before the last step finished)
% p.secondsLeft  estimate; the expected durations are rescaled by the speed observed so far
% p.current      name of the running step ('' if none)
% p.text         e.g. '43 % - about 4 min left (pam 3.00 mA)'
%
% Speed factor: actual / expected time over the finished heavy steps (expected >= 20 s: phantom build,
% OSS-DBS field solve), which predict the remaining PAM run best; over all finished steps if no heavy
% one has finished yet. 'start MATLAB' is never used (licence check and disk cache, not compute speed).
% Applied once at least 20 s of expected work has finished, clamped to [0.25, 6]. A step running past
% its estimate shows 'almost done' instead of a time.

if nargin < 2 || isempty(nowPosix), nowPosix = posixtime(datetime('now')); end
steps = status.steps;
if isempty(steps)
    p = struct('percent', 0, 'secondsLeft', NaN, 'current', '', 'text', 'starting');
    return
end
exp_   = [steps.expected_s];
st     = {steps.status};
isDone = ismember(st, {'pass', 'warn', 'fail', 'skip', 'cancelled'});
isRun  = strcmp(st, 'running');

doneExp = sum(exp_(isDone));
factor  = 1;
useful  = isDone & ~strcmp({steps.name}, 'start MATLAB');
heavy   = useful & exp_ >= 20;
if any(heavy), useful = heavy; end
if sum(exp_(useful)) >= 20
    act = 0;
    for i = find(useful)
        if isfield(steps, 'seconds') && ~isempty(steps(i).seconds), act = act + steps(i).seconds; end
    end
    factor = min(max(act / sum(exp_(useful)), 0.25), 6);
end

current = ''; runFrac = 0; runLeft = 0; overdue = false;
iRun = find(isRun, 1);
if ~isempty(iRun)
    current = steps(iRun).name;
    e = max(nowPosix - steps(iRun).started, 0);
    expected = exp_(iRun) * factor;
    runFrac = min(e / max(expected, eps), 0.95);
    runLeft = max(expected - e, min(5, expected));
    overdue = e > expected;
end
pendLeft = sum(exp_(~isDone & ~isRun)) * factor;

total = sum(exp_);
pct = 100 * (doneExp + runFrac * sum(exp_(isRun))) / max(total, eps);
if ~all(isDone), pct = min(pct, 99); end
p.percent     = pct;
p.secondsLeft = runLeft + pendLeft;
p.current     = current;
p.text        = sprintf('%d %% - %s', floor(pct), leftText(p.secondsLeft, overdue && pendLeft == 0));
if ~isempty(current), p.text = sprintf('%s (%s)', p.text, current); end
end

function s = leftText(sec, lastStepOverdue)
if lastStepOverdue
    s = 'almost done';
elseif all(sec < 1)
    s = 'finishing';
elseif sec < 90
    s = 'about 1 min left';
else
    s = sprintf('about %d min left', round(sec / 60));
end
end
