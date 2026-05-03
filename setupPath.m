function setupPath()
% SETUPPATH  Add CapsulePredictor folders to the MATLAB path.
%
% Usage: run once per MATLAB session before calling capsulePredictor.

here = fileparts(mfilename('fullpath'));
addpath(fullfile(here, 'src'));
addpath(fullfile(here, 'src', 'helpers'));
addpath(fullfile(here, 'src', 'gui'));
addpath(fullfile(here, 'reference_data'));
fprintf('CapsulePredictor: paths added.\n');
end
