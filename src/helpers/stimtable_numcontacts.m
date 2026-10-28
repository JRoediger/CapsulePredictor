function n = stimtable_numcontacts(T)
% STIMTABLE_NUMCONTACTS  Number of contact columns (c1..cK) in a StimTable.
names = T.Properties.VariableNames;
n = sum(~cellfun(@isempty, regexp(names, '^c\d+$', 'once')));
end
