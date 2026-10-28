function capsulePredictor(patientDir)
% CAPSULEPREDICTOR  Predict the probability of stimulation-induced motor
% contractions for Lead-DBS stimulation settings (Roediger et al. 2026).
%
% Usage
%   capsulePredictor()            % opens a folder-selection dialog
%   capsulePredictor(patientDir)  % uses the provided path
%
% Inputs
%   patientDir - absolute path to a Lead-DBS BIDS subject derivative folder
%                (.../derivatives/leaddbs/sub-XYZ) with a completed
%                postoperative electrode reconstruction.
%
% Behaviour
%   - Loads or creates <patientDir>/stimulations/predictions/
%       MotorContractions_Roediger2026/StimTable.mat (schema 2.0; a 1.x
%     table is migrated in place, the original is kept as a backup copy).
%   - Opens an editable table; each row is one stimulation setting
%     (hemisphere, amplitude, pulse width, contact and case fractions)
%     evaluated with one feature set: ten-segment PAM (primary), VTA,
%     E-field or distance (see stimtable_featuresets).
%   - On 'Run', validates rows then executes feature extraction and the
%     marginalised GLME prediction for any row whose PredictedProb is NaN.
%     The table is saved after every row so an interrupted batch resumes.
%
% Scope: postoperative electrodes reconstructed with Lead-DBS only.
% Intraoperative test electrodes are not supported in this release.

fprintf([ ...
    '------------------------------------------------------------------\n' ...
    ' CapsulePredictor %s - research prototype, NOT a medical device.\n' ...
    ' Do NOT use to inform clinical decisions, DBS programming, surgical\n' ...
    ' planning or any patient-care activity. See DISCLAIMER.md, LICENSE.\n' ...
    ' Scope: postoperative Lead-DBS reconstructions only (intraoperative\n' ...
    ' test electrodes are not supported in this release).\n' ...
    '------------------------------------------------------------------\n'], ...
    capsule_version());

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
setpref(PREF_GROUP, PREF_NAME, patientDir);   % last-folder convenience only

% Toolbox folders (src/stimfit is StimFit-only and deliberately not added).
here = fileparts(mfilename('fullpath'));
addpath(here, fullfile(here, 'helpers'), fullfile(here, 'gui'), ...
    fullfile(here, 'features'), fullfile(here, 'env'));

% Lead-DBS compatibility (entry points, ext_oss_env support, commit record)
% and the bundled PLIC_Sahin2026 connectome (copied into Lead-DBS on first
% launch, no-op afterwards).
check_leaddbs_compat();
ensure_connectome_installed();

% Validate patient folder + load reconstruction for the contact count.
recoFiles = dir(fullfile(patientDir, 'reconstruction', '*_desc-reconstruction.mat'));
recoFiles = recoFiles(~startsWith({recoFiles.name}, '.'));
if isempty(recoFiles)
    error('capsulePredictor:no_recon', ...
        'No reconstruction file in %s/reconstruction/', patientDir);
end
recon   = load(fullfile(recoFiles(1).folder, recoFiles(1).name));
elmodel = ea_get_first_notempty_elmodel(recon.reco.props);
opts.elmodel = elmodel;
opts = ea_resolve_elspec(opts);
numContacts = opts.elspec.numContacts;

% Output dir + table file.
predDir = fullfile(patientDir, 'stimulations', 'predictions', 'MotorContractions_Roediger2026');
if ~isfolder(predDir)
    mkdir(predDir);
end
tableFile = fullfile(predDir, 'StimTable.mat');

if isfile(tableFile)
    s = load(tableFile);
    T = s.StimTable;
    if ~istable(T) || width(T) == 0
        T = stimtable_create(numContacts);
    end
    existing = stimtable_numcontacts(T);
    if existing > 0 && existing ~= numContacts
        error('capsulePredictor:contact_mismatch', ...
            'Existing StimTable has %d contact columns but electrode %s expects %d.', ...
            existing, elmodel, numContacts);
    end
    [T, migrated] = stimtable_migrate(T, numContacts);
    if migrated
        backup = fullfile(predDir, 'StimTable_backup_v1.mat');
        if ~isfile(backup)
            copyfile(tableFile, backup);
        end
        StimTable = T;
        save(tableFile, 'StimTable');
        fprintf('CapsulePredictor: StimTable migrated to schema 2.0 (backup: %s).\n', backup);
    end
else
    T = stimtable_create(numContacts);
end

capsule_stimtable_gui(T, tableFile, patientDir, numContacts, elmodel);
end
