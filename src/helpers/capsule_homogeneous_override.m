function out = capsule_homogeneous_override(action, options)
% CAPSULE_HOMOGENEOUS_OVERRIDE  Guarded path shadow for the homogeneous grey-matter conductor.
%
%   capsule_homogeneous_override('check')            error if the installed Lead-DBS
%                                                    ea_segment_MRI.m is not the version the
%                                                    override copy was derived from
%   c = capsule_homogeneous_override('activate', options)
%                                                    if options.forceGrayMatterOnly: check, then
%                                                    prepend src/leaddbs_overrides to the path;
%                                                    returns an onCleanup that removes it again.
%                                                    Otherwise returns [] and touches nothing.
%
% Why: Lead-DBS offers no hook between writing segmask.nii and starting OSS-DBS, and its
% 'Homogeneous' conductivity option is a constant 0.2 S/m, not ColeCole4 grey matter. The
% August 2026 cohort batch used the same shadow; here it is scoped to one run and refuses to
% shadow a Lead-DBS version it was not derived from. SPM runs never load the override.

% SHA-256 of ext_libs/OSS-DBS/genvat_butenko/ea_segment_MRI.m at Lead-DBS 89ff5606c
DERIVED_FROM_SHA256 = '6603c48bc03c83b6adba1449528beeac30b81b8b273af1fdcdaa7336f0c560af';

overrideDir = fullfile(fileparts(fileparts(mfilename('fullpath'))), 'leaddbs_overrides');

switch lower(action)
    case 'check'
        local_check(DERIVED_FROM_SHA256);
        out = true;
    case 'activate'
        out = [];
        if nargin < 2 || ~isfield(options, 'forceGrayMatterOnly') || ~options.forceGrayMatterOnly
            return
        end
        local_check(DERIVED_FROM_SHA256);
        addpath(overrideDir, '-begin');
        out = onCleanup(@() rmpath(overrideDir));
        w = which('ea_segment_MRI');
        assert(startsWith(w, overrideDir), 'capsule_homogeneous_override:notShadowing', ...
            'ea_segment_MRI resolves to %s instead of the override', w);
    otherwise
        error('capsule_homogeneous_override:action', 'action must be ''check'' or ''activate''');
end
end

function local_check(expected)
root = ea_getearoot();
f = fullfile(root, 'ext_libs', 'OSS-DBS', 'genvat_butenko', 'ea_segment_MRI.m');
assert(isfile(f), 'capsule_homogeneous_override:noLeadDBS', 'Lead-DBS ea_segment_MRI.m not found at %s', f);
md = java.security.MessageDigest.getInstance('SHA-256');
h = reshape(dec2hex(typecast(md.digest(uint8(fileread(f))), 'uint8'), 2)', 1, []);
if ~strcmpi(h, expected)
    error('capsule_homogeneous_override:leaddbsChanged', ...
        ['The homogeneous conductor is refused: Lead-DBS ea_segment_MRI.m (%s) differs from the version ' ...
         'the override was derived from (commit 89ff5606c). Re-derive src/leaddbs_overrides/ea_segment_MRI.m ' ...
         'and update DERIVED_FROM_SHA256, or run with ''Conductor'', ''spm''.'], f);
end
end
