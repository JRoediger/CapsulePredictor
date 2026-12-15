function plan = capsule_selftest_plan()
% CAPSULE_SELFTEST_PLAN  The default end-to-end self-test on the synthetic phantom subject
% (capsule_phantom_subject): rows, acceptance thresholds and the expected duration of every step.
%
%   plan = capsule_selftest_plan()
%
%   plan.phantomVersion   bump whenever capsule_phantom_subject or the rows change; the expectations
%                         file is tests/selftest_expected/phantom_v<N>.json
%   plan.rows             struct array (featureset, hemisphere, amplitude, contact, ipg, pulsewidth)
%   plan.tol              thresholds on max(|dp|, |dCI bounds|) (capsule_selftest_deviation):
%                                                  <= prob_pass  -> pass
%                                                  <= prob_fail  -> imperfect fit (warn)
%                                                  otherwise          -> fail
%                         feat_abs per feature set: feature deviation beyond it fails the row
%   plan.seconds          expected step durations for the progress estimate
%
% Rows: distance, E-field and VTA at 1-5 mA (after the one OSS-DBS field solve per hemisphere the
% extra amplitudes cost ~2 s each) and one PAM row at 4 mA (each PAM row is a full OSS-DBS + NEURON
% run, ~6 min). On the phantom the probabilities climb steeply between 3 and 5 mA and 4 mA sits near
% p = 0.5, where a deviation in the features moves the probability most. All amplitudes are inside
% the trained range (0.5-7 mA).
%
% Durations measured on the reference workstation (Linux, 2026-12-08, Lead-DBS 89ff5606c, pinned
% OSS-DBS env 0.2.0); the progress display rescales them by the speed observed during the run.

plan.phantomVersion = 1;
plan.expectedFile   = sprintf('phantom_v%d.json', plan.phantomVersion);
plan.hemisphere     = 'right';
plan.contact        = 2;

rows = struct('featureset', {}, 'hemisphere', {}, 'amplitude', {}, 'contact', {}, 'ipg', {}, 'pulsewidth', {});
for fs = {'distance', 'efield', 'vta'}
    for amp = [1 2 3 4 5]
        rows(end+1) = newRow(fs{1}, amp, plan); %#ok<AGROW>
    end
end
rows(end+1) = newRow('pam', 4, plan);
plan.rows = rows;

plan.tol.prob_pass = 0.01;
plan.tol.prob_fail = 0.05;
plan.tol.feat_abs  = struct('distance', 1e-3, ...  % mm; pure geometry, ANTs point transform in single precision
                            'efield', 250, ...     % V/m
                            'vta', 35, ...         % percent of fibres
                            'pam', 20);            % percent activation points

plan.seconds.startup  = 20;    % background MATLAB start + path (5 s on the reference workstation; slower on Windows / network licences)
plan.seconds.checks   = 8;     % compatibility, environment, aggregation and apply-layer goldens
plan.seconds.phantom  = 30;    % capsule_phantom_subject
plan.seconds.row      = struct('distance', 2, 'efield', 2, 'vta', 2, 'pam', 385);
plan.seconds.firstRow = struct('distance', 9, 'efield', 60, 'vta', 2, 'pam', 385);   % context / field solve; PAM at 4 mA
end

function r = newRow(fs, amp, plan)
r = struct('featureset', fs, 'hemisphere', plan.hemisphere, 'amplitude', amp, ...
           'contact', plan.contact, 'ipg', 100, 'pulsewidth', 60);
end
