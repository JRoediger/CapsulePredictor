function out = capsule_selftest_json(action, file, value)
% CAPSULE_SELFTEST_JSON  Read / write the self-test's small state files so that a reader in another
% MATLAB process never sees a half-written file.
%
%   s = capsule_selftest_json('read', file)          [] if missing or unreadable (retried briefly)
%   capsule_selftest_json('write', file, s)          writes <file>.tmp<random>, then renames over file

switch action
    case 'read'
        out = [];
        for attempt = 1:3
            if ~isfile(file), return, end
            try
                out = jsondecode(fileread(file));
                return
            catch
                pause(0.2);   % the writer renames atomically, but some file systems (network shares) lag
            end
        end
    case 'write'
        d = fileparts(file);
        if ~isempty(d) && ~isfolder(d), mkdir(d); end
        tmp = sprintf('%s.tmp%06d', file, randi(999999));
        fid = fopen(tmp, 'w');
        assert(fid > 0, 'capsule_selftest_json:write', 'Cannot write %s', tmp);
        fprintf(fid, '%s', jsonencode(value, 'PrettyPrint', true));
        fclose(fid);
        movefile(tmp, file, 'f');
        out = file;
    otherwise
        error('capsule_selftest_json:action', 'Unknown action ''%s''.', action);
end
end
