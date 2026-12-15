function setupPath()
% SETUPPATH  Add CapsulePredictor folders to the MATLAB path.
%
% Usage: run once per MATLAB session before calling capsulePredictor.

here = fileparts(mfilename('fullpath'));
addpath(here);                               % capsulePredictor_selftest.m
addpath(fullfile(here, 'src'));
addpath(fullfile(here, 'src', 'env'));       % environment bootstrap, compatibility check, provenance
if isfolder(fullfile(here, 'src', 'features'))  % feature engines
    addpath(fullfile(here, 'src', 'features'));
end
addpath(fullfile(here, 'src', 'helpers'));
addpath(fullfile(here, 'src', 'gui'));
addpath(fullfile(here, 'src', 'selftest'));     % phantom self-test, background runner, GUI badge state
addpath(fullfile(here, 'reference_data'));
fprintf('CapsulePredictor %s: paths added. Run capsulePredictor_selftest(''full'') once to verify the installation (~10 min, no patient data).\n', capsule_version());
end
