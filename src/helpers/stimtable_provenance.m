function P = stimtable_provenance(featureSet, modelFile, envPath, ossRunFolder, runtimeMin, fallbackHash)
% STIMTABLE_PROVENANCE  Provenance stamp for one StimTable row.
%
%   P = stimtable_provenance(featureSet, modelFile, envPath, ossRunFolder, runtimeMin, fallbackHash)
%
% Thin wrapper around Chat 2's capsule_env_info (src/env/), which is the
% single source for FeatureSet, ToolboxVersion, ModelHash, EnvVersion,
% LeadDBSCommit and Timestamp and also writes a provenance file into the
% OSS-DBS run folder:
%
%   capsule_env_info('EnvPath', envPath, 'ModelFile', modelFile, ...
%                    'FeatureSet', featureSet, 'WriteTo', ossRunFolder)
%
% Returns a struct whose fields are the StimTable provenance columns:
%   FeatureUnit, ToolboxVersion, ModelHash, EnvVersion, LeadDBSCommit,
%   Timestamp (strings) and Runtime_min (double).
%
% Inputs
%   featureSet    registry key ('pam', 'vta', 'efield', 'distance')
%   modelFile     path of reference_data/models/<set>.mat ('' if the caller
%                 supplied a model struct; then ModelHash = fallbackHash)
%   envPath       pinned OSS-DBS env path ('' for feature sets without
%                 simulation -> EnvVersion "n/a (no simulation)")
%   ossRunFolder  <patient>/stimulations/native/<stimLabel> if it exists,
%                 '' otherwise (no provenance file written)
%   runtimeMin    feature-extraction time in minutes
%   fallbackHash  hash computed by the caller, used if capsule_env_info
%                 cannot provide one
%
% If capsule_env_info fails, the row is still completed with
% ToolboxVersion from capsule_version(), a local timestamp and
% "unavailable" for the rest, so provenance never loses a prediction.

if nargin < 6, fallbackHash = 'unavailable'; end
fs = stimtable_featuresets(featureSet);

args = {'FeatureSet', fs.key};
if ~isempty(modelFile),    args = [args, {'ModelFile', modelFile}]; end
if ~isempty(envPath),      args = [args, {'EnvPath', envPath}]; end
if ~isempty(ossRunFolder) && isfolder(ossRunFolder)
    args = [args, {'WriteTo', ossRunFolder}];
end

P.FeatureUnit    = string(fs.unit);
P.ToolboxVersion = string(capsule_version());
P.ModelHash      = string(fallbackHash);
P.EnvVersion     = "unavailable";
P.LeadDBSCommit  = "unavailable";
P.Timestamp      = string(datetime('now', 'TimeZone', 'local', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ssXXX'));
try
    info = capsule_env_info(args{:});
    for f = {'ToolboxVersion', 'ModelHash', 'EnvVersion', 'LeadDBSCommit', 'Timestamp'}
        if isfield(info, f{1}) && ~isempty(info.(f{1})) && strlength(string(info.(f{1}))) > 0
            P.(f{1}) = string(info.(f{1}));
        end
    end
catch ME
    warning('stimtable_provenance:env_info', ...
        'capsule_env_info failed (%s); provenance recorded as "unavailable".', ME.message);
end
if ~fs.needsOSS
    P.EnvVersion = "n/a (no simulation)";
end
P.Runtime_min = double(runtimeMin);
end
