# Lead-DBS overrides (not on the path by default)

`ea_segment_MRI.m` is a copy of the Lead-DBS function of the same name (commit
89ff5606c) with one block appended: when `options.forceGrayMatterOnly` is true, the
segmentation mask written for OSS-DBS is set to grey matter everywhere, which yields the
homogeneous ColeCole4 grey-matter conductor (`build_options_for_pam(dir, 'Conductor',
'homogeneous')`).

`capsule_homogeneous_override('activate', options)` prepends this folder to the MATLAB
path for one run and removes it again (onCleanup), after checking that the installed
Lead-DBS `ea_segment_MRI.m` still has the SHA-256 this copy was derived from. A different
hash refuses the homogeneous conductor instead of shadowing a newer Lead-DBS version;
SPM runs never load this folder. Re-derive the copy and update the hash in
`capsule_homogeneous_override.m` when Lead-DBS changes the function.
