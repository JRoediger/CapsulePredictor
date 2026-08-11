function root = capspam_root()
% CAPSPAM_ROOT  Locate the CapsPAM repository from within CapsulePredictor.
%
% CapsulePredictor calls into CapsPAM's research-scripts folder (for
% create_merged_tract_connectome.m). That location used to be hardcoded as an
% absolute path ('F:\IC-PAM\CapsPAM\scripts'), which had to be hand-edited on
% every workstation and silently broke whichever machine did not match.
%
% Resolution order (first hit wins):
%   1. STIMFIT_CAPSPAM environment variable -- explicit override.
%   2. Already on the MATLAB path (derived from create_merged_tract_connectome).
%   3. Sibling of the CapsulePredictor repo -- the conventional layout, e.g.
%      <IC-PAM>/CapsulePredictor and <IC-PAM>/CapsPAM.
%   4. Legacy absolute locations, for backward compatibility with
%      workstations set up before this function existed.
%
% Note this deliberately does NOT reuse StimFit_v2's Helpers/stimfit_paths.m:
% CapsulePredictor is usable standalone (StimFit_v2 need not be on the path),
% and that function derives its anchor from the StimFit_v2 repo layout, which
% does not exist here.

persistent cached
if ~isempty(cached)
    root = cached;
    return
end

% 1. environment variable
v = getenv('STIMFIT_CAPSPAM');
if ~isempty(v)
    if ~isfolder(v)
        error('capspam_root:badEnv', ...
            'STIMFIT_CAPSPAM = "%s" but that folder does not exist.', v);
    end
    cached = v;  root = v;  return
end

% 2. already on the MATLAB path: <root>/scripts/create_merged_tract_connectome.m
w = which('create_merged_tract_connectome');
if ~isempty(w)
    candidate = fileparts(fileparts(w));
    if isfolder(candidate)
        cached = candidate;  root = candidate;  return
    end
end

% 3. conventional layout: sibling of the CapsulePredictor repo
capsRoot = fileparts(fileparts(fileparts(mfilename('fullpath'))));  % <root>/src/helpers/this.m
parent = fileparts(capsRoot);
cand = { ...
    fullfile(parent, 'CapsPAM'), ...
    fullfile(fileparts(parent), 'CapsPAM'), ...
    fullfile(fileparts(parent), 'IC-PAM', 'CapsPAM')};

% 4. legacy absolute locations -- BACKWARD COMPATIBILITY ONLY
if ispc
    cand{end+1} = fullfile('F:', 'IC-PAM', 'CapsPAM');
else
    cand{end+1} = fullfile('/mnt', 'data', 'IC-PAM', 'CapsPAM');
end

for i = 1:numel(cand)
    if isfolder(cand{i})
        cached = cand{i};  root = cand{i};  return
    end
end

error('capspam_root:notFound', ...
    ['Could not locate the CapsPAM repository.\n' ...
     'Set the STIMFIT_CAPSPAM environment variable to its path.\n' ...
     'Searched: %s'], strjoin(cand, ', '));
end
