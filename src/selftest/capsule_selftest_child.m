function capsule_selftest_child(stateDir)
% CAPSULE_SELFTEST_CHILD  Entry point of the background self-test process (capsule_selftest_background).
% Runs the default phantom self-test, writing progress to <stateDir>/status.json and the result to the
% self-test record (capsule_selftest_state). Not meant to be called by hand: use
% capsulePredictor_selftest('full') for a foreground run.

statusFile = fullfile(stateDir, 'status.json');
try
    res = capsulePredictor_selftest('full', '', 'StatusFile', statusFile, ...
        'StopFile', fullfile(stateDir, 'stop.flag'), 'Throw', false, 'Record', true);
    fprintf('\nBackground self-test finished: %s\n', res.verdict);
catch ME
    fprintf(2, '\nBackground self-test crashed: %s\n', getReport(ME, 'extended', 'hyperlinks', 'off'));
    s = capsule_selftest_json('read', statusFile);
    if ~isempty(s)
        s.state = 'error';
        s.error = ME.message;
        s.updated = posixtime(datetime('now'));
        capsule_selftest_json('write', statusFile, s);
    end
end
end
