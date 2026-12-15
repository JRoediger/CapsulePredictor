function tests = test_stimfit_library_status
% TEST_STIMFIT_LIBRARY_STATUS  Which hemispheres offer the StimFit-facing *_postop models
% (stimfit_library_status), on synthetic StimFit libraries in tempdir: no library, complete and
% stamped, incomplete, side stamps naming another patient or side, an unstamped (older) library,
% two StimFit model ids holding a library. Data-free; no Lead-DBS needed.
%   Run:  runtests('tests/test_stimfit_library_status.m')
tests = functiontests(localfunctions);
end

function setupOnce(tc)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(root, 'src'), fullfile(root, 'src', 'features'), fullfile(root, 'src', 'helpers'));
tc.TestData.tmp = tempname; mkdir(tc.TestData.tmp);
end

function teardownOnce(tc)
rmdir(tc.TestData.tmp, 's');
end

function testNoLibrary(tc)
pd = make_patient(tc, 'none');
A = stimfit_library_status(pd, 8);
tc.verifyFalse(A.any);
tc.verifyEmpty(A.sides);
tc.verifySubstring(A.right.reason, 'no StimFit E-field library for the right side');
tc.verifySubstring(A.text, 'not offered');
end

function testCompleteStampedOneSide(tc)
pd = make_patient(tc, 'one');
write_library(pd, 'right', 'legacy', '', 8, 'stamp');
A = stimfit_library_status(pd, 8);
tc.verifyTrue(A.right.available);
tc.verifyTrue(A.right.stamped);
tc.verifyEqual(A.right.layout, 'legacy');
tc.verifyFalse(A.left.available);
tc.verifyEqual(A.sides, {'right'});
tc.verifySubstring(A.text, 'right side only');
tc.verifySubstring(A.text, 'different processing pipeline');
end

function testBothSidesRefactored(tc)
pd = make_patient(tc, 'both');
write_library(pd, 'right', 'refactored', 'model_a', 8, 'stamp');
write_library(pd, 'left', 'refactored', 'model_a', 8, 'stamp');
A = stimfit_library_status(pd, 8);
tc.verifyEqual(A.sides, {'right', 'left'});
tc.verifyEqual(A.left.modelId, 'model_a');
tc.verifySubstring(A.text, 'both sides');
end

function testIncomplete(tc)
pd = make_patient(tc, 'incomplete');
write_library(pd, 'right', 'legacy', '', 7, 'stamp');      % 7 templates for an 8-contact lead
A = stimfit_library_status(pd, 8);
tc.verifyFalse(A.right.available);
tc.verifySubstring(A.right.reason, 'incomplete (1 file(s) missing)');
end

function testStampOtherPatient(tc)
pd = make_patient(tc, 'otherpatient');
write_library(pd, 'right', 'legacy', '', 8, 'otherSubject');
A = stimfit_library_status(pd, 8);
tc.verifyFalse(A.right.available);
tc.verifySubstring(A.right.reason, 'name another patient or side');
end

function testStampOtherSide(tc)
pd = make_patient(tc, 'otherside');
write_library(pd, 'right', 'legacy', '', 8, 'otherSide');
A = stimfit_library_status(pd, 8);
tc.verifyFalse(A.right.available);
tc.verifySubstring(A.right.reason, 'name another patient or side');
end

function testUnstampedAccepted(tc)
pd = make_patient(tc, 'unstamped');
write_library(pd, 'left', 'legacy', '', 8, 'none');
A = stimfit_library_status(pd, 8);
tc.verifyTrue(A.left.available);
tc.verifyFalse(A.left.stamped);
end

function testAmbiguous(tc)
pd = make_patient(tc, 'ambiguous');
write_library(pd, 'right', 'refactored', 'model_a', 8, 'stamp');
write_library(pd, 'right', 'refactored', 'model_b', 8, 'stamp');
A = stimfit_library_status(pd, 8);
tc.verifyFalse(A.right.available);
tc.verifySubstring(A.right.reason, 'model_a');
tc.verifySubstring(A.right.reason, 'model_b');
end

% --- fastfield_library_check: side stamps and template maxima vs the reconstruction --------
function testCheckGeometryMatches(tc)
[B, ctx] = check_fixture(zeros(8, 3));                     % every maximum on its contact
chk = fastfield_library_check(B, ctx, '/data/sub-check');
tc.verifyTrue(chk.ok);
tc.verifyEqual(chk.coords, 'scrf');
tc.verifyEqual(chk.stamps, 'ok');
tc.verifyLessThan(max(chk.dOwn), 1e-12);
end

function testCheckGeometrySmallOffsetPasses(tc)
off = zeros(8, 3); off(:, 1) = 0.15;                       % the largest offset seen on valid libraries
[B, ctx] = check_fixture(off);
tc.verifyTrue(fastfield_library_check(B, ctx, '/data/sub-check').ok);
end

function testCheckGeometryShiftedFails(tc)
off = zeros(8, 3); off(3, :) = [0 0.9 0];                  % template 3 0.9 mm off its contact
[B, ctx] = check_fixture(off);
chk = fastfield_library_check(B, ctx, '/data/sub-check');
tc.verifyFalse(chk.ok);
tc.verifySubstring(chk.message, 'template(s) c3');
tc.verifySubstring(chk.message, '0.90 mm');
end

function testCheckWholeLeadMovedFails(tc)
[B, ctx] = check_fixture(repmat([0 0 2], 8, 1));          % re-localised electrode: all templates 2 mm off
chk = fastfield_library_check(B, ctx, '/data/sub-check');
tc.verifyFalse(chk.ok);
tc.verifySubstring(chk.message, 're-localised');
end

function testCheckStampMismatchFails(tc)
[B, ctx] = check_fixture(zeros(8, 3));
B.sideStamps(4).side = 'left';                             % one template stamped for the other side
chk = fastfield_library_check(B, ctx, '/data/sub-check');
tc.verifyFalse(chk.ok);
tc.verifyEqual(chk.stamps, 'mismatch');
end

function testCheckNoReconstructionSkipsGeometry(tc)
[B, ctx] = check_fixture(repmat([0 0 2], 8, 1));
ctx = rmfield(ctx, 'reco');                                % synthetic libraries in the engine tests
chk = fastfield_library_check(B, ctx, '/data/sub-check');
tc.verifyTrue(chk.ok);
tc.verifyEqual(chk.coords, '');
end

function testCheckNativeWithoutScrf(tc)
[B, ctx] = check_fixture(zeros(8, 3));
ctx.reco.native = ctx.reco.scrf; ctx.reco = rmfield(ctx.reco, 'scrf');
chk = fastfield_library_check(B, ctx, '/data/sub-check');
tc.verifyTrue(chk.ok);
tc.verifyEqual(chk.coords, 'native');
end

% --- helpers ---------------------------------------------------------------
function [B, ctx] = check_fixture(offset)
% B8 lead geometry: contacts 1.5 mm apart along z (rings) / 0.9 mm across (segments), right side.
C = [0 0 0; 0.75 0 1.5; -0.4 0.65 1.5; -0.4 -0.65 1.5; 0.75 0 3; -0.4 0.65 3; -0.4 -0.65 3; 0 0 4.5] + [12 -10 -6];
B = struct('K', 8, 'templateMax', C + offset, ...
    'sideStamps', repmat(struct('subject', 'sub-check', 'side', 'right'), 9, 1));
reco.scrf.coords_mm = {C, []};
ctx = struct('side', 'right', 'sideIdx', 1, 'reco', reco);
end

function pd = make_patient(tc, name)
pd = fullfile(tc.TestData.tmp, name, ['sub-' name]);
mkdir(pd);
end

function write_library(pd, side, layout, modelId, nTemplates, stampMode)
% A StimFit library in the layout stimfit_library_paths reads: grid_native_<side>.mat and
% <emodel>/c%02d_a50_efield_<side>.mat; tiny arrays, since the status reads names and stamps only.
emodel = 'elmov_mA_Heterogeneous_ColeCole4';
if strcmp(layout, 'legacy')
    native = fullfile(pd, 'StimFit', 'native');
else
    native = fullfile(pd, 'StimFit', 'cache', modelId, 'native');
end
if ~isfolder(fullfile(native, emodel)), mkdir(fullfile(native, emodel)); end
[~, subj] = fileparts(pd);
st = struct('subject', subj, 'side', side, 'sideCode', double(strcmp(side, 'left')));
switch stampMode
    case 'otherSubject', st.subject = 'sub-someoneelse';
    case 'otherSide',    st.side = setdiff({'right', 'left'}, side); st.side = st.side{1};
end
grid_native = zeros(2, 2, 2, 3); %#ok<NASGU>
eg_4D = ones(2, 2, 2, 3); %#ok<NASGU>
sideStamp = st; %#ok<NASGU>
vars = {'grid_native'}; if ~strcmp(stampMode, 'none'), vars{end + 1} = 'sideStamp'; end
save(fullfile(native, ['grid_native_' side '.mat']), vars{:});
vars = {'eg_4D'}; if ~strcmp(stampMode, 'none'), vars{end + 1} = 'sideStamp'; end
for k = 1:nTemplates
    save(fullfile(native, emodel, sprintf('c%02d_a50_efield_%s.mat', k, side)), vars{:});
end
end
