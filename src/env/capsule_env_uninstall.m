function capsule_env_uninstall(varargin)
% CAPSULE_ENV_UNINSTALL  Remove what CapsulePredictor installed on this machine.
%
%   capsule_env_uninstall()                         remove the pinned OSS-DBS env + CapsulePredictor prefs (asks first)
%   capsule_env_uninstall('What', 'all')            env + prefs + the PLIC_Sahin2026 copies (plain and merged) in Lead-DBS's connectome folder
%   capsule_env_uninstall('What', {'env'})          any subset of {'env','prefs','connectome'}
%   capsule_env_uninstall(..., 'Neuron', true)      ALSO remove NEURON (Windows: <ea_prefsdir>/neuron and its
%                                                   HKCU registry key). Off by default: Lead-DBS's own OSS-DBS
%                                                   uses the same installation.
%   capsule_env_uninstall(..., 'DryRun', true)      list what would be removed, remove nothing
%   capsule_env_uninstall(..., 'Yes', true)         skip the confirmation prompt (scripts, tests)
%
% Never touched: miniforge itself, Lead-DBS's own 'ossdbsv2' env, ea_prefs_user.m / .mat, the user's
% patient folders (StimTable.mat and stimulations/ stay). The pinned env is shared with StimFit; removing
% it means StimFit rebuilds it on its next run.

p = inputParser;
p.addParameter('What', {'env', 'prefs'}, @(x) ischar(x) || isstring(x) || iscellstr(x));
p.addParameter('Neuron', false, @islogical);
p.addParameter('DryRun', false, @islogical);
p.addParameter('Yes', false, @islogical);
p.parse(varargin{:});
o = p.Results;
if isstring(o.What), o.What = cellstr(o.What); if isscalar(o.What), o.What = o.What{1}; end, end
if ischar(o.What)
    if strcmpi(o.What, 'all')
        o.What = {'env', 'prefs', 'connectome'};
    else
        o.What = {o.What};
    end
end

pins = ensure_capsule_ossdbs_env('pins');
items = {};   % rows: label, path-or-description, action handle

if any(strcmp(o.What, 'env')) && ea_conda.is_installed
    envPath = fullfile(ea_conda.install_path, 'envs', pins.env_name);
    if isfolder(envPath)
        items(end+1, :) = {'OSS-DBS environment (shared with StimFit)', envPath, @() remove_env(envPath)};
    end
end
if any(strcmp(o.What, 'prefs')) && ispref('CapsulePredictor')
    items(end+1, :) = {'MATLAB preference group CapsulePredictor (last patient folder)', 'getpref(''CapsulePredictor'')', @() rmpref('CapsulePredictor')};
end
if any(strcmp(o.What, 'connectome')) && exist('ea_getearoot', 'file') == 2 && exist('ea_getconnectomebase', 'file') == 2
    base = strip(ea_getconnectomebase('dmri_multitract'), 'right', filesep);   % Lead-DBS's connectome folder (prefs.lc.datadir if set)
    legacy = fullfile(ea_getearoot, 'connectomes', 'dMRI_MultiTract');         % where releases up to 1.0.0 copied the plain tract
    mergedDir = fullfile(base, 'PLIC_Sahin2026_merged_full_merged');
    connDir = fullfile(base, 'PLIC_Sahin2026');
    legacyDir = fullfile(legacy, 'PLIC_Sahin2026');
    if isfolder(mergedDir)
        items(end+1, :) = {'merged PLIC_Sahin2026 copy in Lead-DBS''s connectome folder (written by the first PAM run)', mergedDir, @() ea_delete(mergedDir)};
    end
    if isfolder(connDir)
        items(end+1, :) = {'PLIC_Sahin2026 copy in Lead-DBS''s connectome folder', connDir, @() ea_delete(connDir)};
    end
    if isfolder(legacyDir) && ~strcmp(legacyDir, connDir)
        items(end+1, :) = {'PLIC_Sahin2026 copy inside the Lead-DBS folder (installed there by CapsulePredictor up to 1.0.0)', legacyDir, @() ea_delete(legacyDir)};
    end
end
if o.Neuron
    if ispc
        nrn = fullfile(ea_prefsdir, 'neuron');
        if isfolder(nrn)
            items(end+1, :) = {'NEURON (Windows installer; ALSO used by Lead-DBS''s own OSS-DBS)', nrn, @() remove_neuron_windows(nrn)};
        end
    else
        items(end+1, :) = {'NEURON pip package (inside the env; removed with the env)', 'n/a', @() []};
    end
end

if isempty(items)
    fprintf('capsule_env_uninstall: nothing to remove.\n');
    return
end

fprintf('\ncapsule_env_uninstall will remove:\n');
for i = 1:size(items, 1)
    fprintf('  - %s\n      %s\n', items{i, 1}, items{i, 2});
end
if o.DryRun
    fprintf('(dry run, nothing removed)\n');
    return
end
if ~o.Yes
    answer = input('Proceed? [y/N] ', 's');
    if ~any(strcmpi(answer, {'y', 'yes'}))
        fprintf('Aborted.\n');
        return
    end
end
for i = 1:size(items, 1)
    fprintf('Removing %s ...\n', items{i, 1});
    items{i, 3}();
end
fprintf('Done. Lead-DBS''s own environments and preferences were not touched.\n');
end

function remove_env(envPath)
if ea_conda.is_installed
    mamba = ea_conda.mamba_path;
    if ispc, mamba = ['"', mamba, '"']; end
    [~, ~] = system([mamba, ' env remove --yes --prefix "', envPath, '"']);
end
if isfolder(envPath)
    ea_delete(envPath);
end
end

function remove_neuron_windows(nrn)
uninstaller = fullfile(nrn, 'uninstall.exe');
if isfile(uninstaller)
    system(['"', uninstaller, '" /S']);
end
if isfolder(nrn)
    ea_delete(nrn);
end
[~, ~] = system('reg delete "HKCU\Software\NEURON_Simulator\nrn" /v Install_Dir /f');
fprintf(['  NOTE: the NEURON installer added PATH / NEURONHOME / PYTHONPATH entries to your user environment\n' ...
         '  variables; the silent uninstaller usually removes them, verify under System > Environment Variables.\n']);
end
