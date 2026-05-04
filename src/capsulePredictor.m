function capsulePredictor(patientDir)
% CAPSULEPREDICTOR  Predict postoperative motor side-effect probability for
% Lead-DBS stimulation settings using a frozen GLME (Roediger 2026).
%
% Usage
%   capsulePredictor()            % opens a folder-selection dialog
%   capsulePredictor(patientDir)  % uses the provided path
%
% Inputs
%   patientDir - absolute path to a Lead-DBS BIDS subject derivative folder
%                (.../derivatives/leaddbs/sub-XYZ).
%
% Behaviour
%   - Loads or creates <patientDir>/stimulations/predictions/
%       MotorContractions_Roediger2026/StimTable.mat
%   - Opens an editable uitable; user adds/edits rows specifying hemisphere,
%     amplitude, pulse width, contact percentages and IPG.
%   - On 'Run', validates rows then executes the OSS-DBS pPAM + GLME pipeline
%     for any row whose PredictedProb is still NaN. ~17 min per row.
%   - Saves StimTable.mat after every row so a crash does not lose work.

% Research-only banner. Printed every launch on purpose — colleagues should
% not be able to forget what they're using.
fprintf([ ...
    '------------------------------------------------------------------\n' ...
    ' CapsulePredictor — research prototype, NOT a medical device.\n' ...
    ' Do NOT use to inform clinical decisions, DBS programming, or any\n' ...
    ' patient-care activity. See DISCLAIMER.md and LICENSE.\n' ...
    '------------------------------------------------------------------\n']);

PREF_GROUP = 'CapsulePredictor';
PREF_NAME  = 'lastPatientDir';

if nargin < 1 || isempty(patientDir)
    if ispref(PREF_GROUP, PREF_NAME) && isfolder(getpref(PREF_GROUP, PREF_NAME))
        startDir = getpref(PREF_GROUP, PREF_NAME);
    else
        startDir = pwd;
    end
    patientDir = uigetdir(startDir, 'Select Lead-DBS patient folder');
    if isequal(patientDir, 0)
        return
    end
end

assert(isfolder(patientDir), 'Patient folder not found: %s', patientDir);

% Remember this folder for the next no-arg invocation.
setpref(PREF_GROUP, PREF_NAME, patientDir);

% Resolve toolbox root + add paths.
here = fileparts(mfilename('fullpath'));
addpath(here);
addpath(fullfile(here, 'helpers'));
addpath(fullfile(here, 'gui'));

% First-run install: copy the bundled PLIC_Sahin2026 connectome into
% Lead-DBS's dMRI_MultiTract folder so OSS-DBS can pick it up. No-op on
% subsequent launches.
ensure_connectome_installed();

% Validate patient folder + load reconstruction for contact count.
recoFiles = dir(fullfile(patientDir, 'reconstruction', '*_desc-reconstruction.mat'));
recoFiles = recoFiles(~startsWith({recoFiles.name}, '.'));
if isempty(recoFiles)
    error('capsulePredictor:no_recon', ...
        'No reconstruction file in %s/reconstruction/', patientDir);
end
recon = load(fullfile(recoFiles(1).folder, recoFiles(1).name));
elmodel = ea_get_first_notempty_elmodel(recon.reco.props);

% Resolve elspec to learn numContacts.
opts.elmodel = elmodel;
opts = ea_resolve_elspec(opts);
numContacts = opts.elspec.numContacts;

% Output dir + table file.
predDir = fullfile(patientDir, 'stimulations', 'predictions', ...
    'MotorContractions_Roediger2026');
if ~isfolder(predDir)
    mkdir(predDir);
end
tableFile = fullfile(predDir, 'StimTable.mat');

if isfile(tableFile)
    s = load(tableFile);
    T = s.StimTable;
    if width(T) == 0 || height(T) == 0
        T = stimtable_create(numContacts);
    end
else
    T = stimtable_create(numContacts);
end

% Sanity check: existing table must match this electrode's contact count.
existingCContacts = sum(startsWith(T.Properties.VariableNames, 'c') & ...
    cellfun(@(n) ~isempty(regexp(n, '^c\d+$', 'once')), T.Properties.VariableNames));
if existingCContacts > 0 && existingCContacts ~= numContacts
    error('capsulePredictor:contact_mismatch', ...
        'Existing StimTable has %d contact columns but electrode %s expects %d.', ...
        existingCContacts, elmodel, numContacts);
end

% Open GUI.
capsule_stimtable_gui(T, tableFile, patientDir, numContacts, elmodel);
end
