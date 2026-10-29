function tpl = lattice_csv_to_template(csvFile, gridFile, amplitude_mA)
% LATTICE_CSV_TO_TEMPLATE  An OSS-DBS lattice solution on the warped StimFit grid, exactly as
% StimFit's get_StimFit_native_fields builds its templates: scattered linear interpolation of
% the three field components (V/mm x 1000 -> V/m), no extrapolation, no clip.
%
%   tpl = lattice_csv_to_template(csvFile, gridFile, amplitude_mA)
%
%   csvFile       <run>/OSS_sim_files_<lh|rh>/Results/E_field_Lattice.csv of a solve at amplitude_mA
%   gridFile      <patient>/StimFit/native/grid_native_<side>.mat (StimFit's warped grid)
%   amplitude_mA  amplitude of the solve; tpl is returned at 1 mA
%   tpl           [Tdim^3 x 3] V/m at 1 mA, rows in grid_native(:) order, NaN outside the lattice
%
% Used by the self-test to compare the template basis (superposition of StimFit's per-contact
% templates) against a direct solve of the same configuration in the same representation.
A = table2array(readtable(csvFile, 'VariableNamingRule', 'preserve'));
C = A(:, 2:4);
g = load(gridFile); Gn = reshape(double(g.grid_native(:, :, :, 1:3)), [], 3);
tpl = nan(size(Gn, 1), 3);
for d = 1:3
    F = scatteredInterpolant(C(:, 1), C(:, 2), C(:, 3), A(:, 4 + d) * 1000, 'linear', 'none');
    tpl(:, d) = F(Gn) / double(amplitude_mA);
end
end
