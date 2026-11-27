function d1_extra_eval()
%D1_EXTRA_EVAL Additional teacher-free experiments on the flights of the final evaluation
% (d1_final_flights: same references, plants and measured-wind series as d1_final_eval).
% They answer the self-review questions listed in rerun/SELF_REVIEW.md.
%
% Controllers (D1_XCTRLS, comma list; default = all):
%   LQR     u = sat(uh - K e)                                    (paper baseline)
%   LQRFF   u = sat(u_ref,k - K e)                               flat feed-forward of the reference
%   LQRW    LQR + analytic wind compensation from F_hat (no training, see wind_comp)
%   LQRFFW  LQRFF + the same wind compensation
%   MPC     linear MPC of the paper (input cost on u - uh)
%   MPCFF   the same MPC with the input cost on u - u_ref,k+j
%   P       deployed controller (alpha = c_S g_L)
%   P_a1    student without gate (alpha = 1)
%   P_cS    alpha = c_S only            P_gL   alpha = g_L(c_LQR) only
%   P_c03 / P_c05  constant alpha = 0.3 / 0.5 (no learned confidence)
%   LQRFFW50  LQRFFW with half of the analytic wind compensation
%   GFFW    LQRFF + the analytic wind compensation scaled by the deployed gate alpha = c_S g_L
%           (the gate of P without the learned residual W)
%   A_<set> / A1_<set>  ridge refit on a feature subset from the stored DAgger statistics
%           (needs D1_DAGGER), flown with the deployed gate / with alpha = 1.
%           sets: full, noF (no F_hat), noPrev (no previews), noRef (no u_ref features),
%                 noE (no error block), onlyF (F_hat only)
% D1_NOISE (comma list of scales, default 0): zero-mean Gaussian measurement noise on the
%   state every controller sees, sigma = scale * [0.01 m; 0.5 deg; 0.05 m/s; 0.02 rad/s]
%   (position, attitude, velocity, body rate). The same noise sequence is used by every
%   controller of a flight. The plant and the metrics use the true state.
% D1_NOWIND = 1 flies the same flights without wind.
% Output D1_OUT/extra_<cond>_<tag>.csv, one row per flight x controller x noise scale.
cfg = d1_config(); lqr = d1_build_lqr(cfg);
cond = d1_getenv_str('D1_COND', 'train'); tag = d1_getenv_str('D1_TAG', 'x');
[stu, conf] = d1_load_deployed(d1_getenv_str('D1_STUDENT', ''), false);
abl = struct('name', {}, 'W', {});
dg = d1_getenv_str('D1_DAGGER', '');
if ~isempty(dg) && ~isempty(stu)
    L = load(dg); abl = ablation_fits(L.D, stu, cfg);
end
all = {'LQR','LQRFF','LQRW','LQRFFW','MPC','MPCFF'};
all = [all, {'LQRFFW50'}];
if ~isempty(stu), all = [all, {'P','P_a1','P_cS','P_gL','P_c03','P_c05','GFFW'}]; end
for a = 1:numel(abl), all = [all, {['A_' abl(a).name], ['A1_' abl(a).name]}]; end %#ok<AGROW>
ctrls = strtrim(strsplit(d1_getenv_str('D1_XCTRLS', strjoin(all, ',')), ','));
assert(isempty(setdiff(ctrls, all)), 'unknown controller in D1_XCTRLS');
noise = str2double(strsplit(d1_getenv_str('D1_NOISE', '0'), ','));
nowind = strcmp(d1_getenv_str('D1_NOWIND', '0'), '1');
mp = []; mpFF = [];
if any(strcmp(ctrls, 'MPC')),   mp   = lmpc_setup(cfg, lqr, 20); end
if any(strcmp(ctrls, 'MPCFF')), mpFF = lmpc_setup(cfg, lqr, 20); end
F = d1_final_flights(cfg, cond);
nF = numel(F); nC = numel(ctrls); nN = numel(noise);
fprintf('EXTRA cond=%s tag=%s flights=%d ctrls=%s noise=%s nowind=%d\n', cond, tag, nF, ...
    strjoin(ctrls, ','), mat2str(noise), nowind);
res = cell(nF, 1);
nW = d1_getenv_num('D1_WORKERS', 0);
if nW > 0 && isempty(gcp('nocreate'))
    clu = parcluster('Processes'); clu.NumWorkers = max(clu.NumWorkers, nW);
    js = fullfile(pwd, 'pool_jobs'); if ~isfolder(js), mkdir(js); end
    clu.JobStorageLocation = js; parpool(clu, nW);
end
parfor (i = 1:nF, nW)
    f = F(i); if nowind, f.ds = []; end
    T = d1_case_len(f.Xref, cfg); r = cell(nC*nN, 9); q = 0;
    for n = 1:nN
        rs = RandStream('twister', 'Seed', 880000 + i);          % same noise for all controllers
        sig = noise(n) * [0.01*ones(3,1); deg2rad(0.5)*ones(3,1); 0.05*ones(3,1); 0.02*ones(3,1)];
        Nz = sig .* randn(rs, 12, T);
        for c = 1:nC
            m = fly(ctrls{c}, f, Nz, cfg, lqr, stu, conf, abl, mp, mpFF);
            q = q + 1;
            r(q, :) = {ctrls{c}, noise(n), double(m.ok), m.nDiv, m.pos, m.pmax, m.duRms, m.alpha, m.sat};
        end
    end
    res{i} = r;
    fprintf('XFL %4d %s\n', i, f.id);
end
rows = {};
for i = 1:nF
    f = F(i); r = res{i};
    for q = 1:size(r, 1)
        rows(end+1, :) = [{cond, tag, i, f.family, f.level, f.ref, f.plant, f.wind}, r(q, :)]; %#ok<AGROW>
    end
end
out = d1_getenv_str('D1_OUT', fullfile('results', 'extra_eval'));
if ~isfolder(out), mkdir(out); end
Tb = cell2table(rows, 'VariableNames', {'cond','tag','flight','family','level','ref','plant','wind', ...
    'ctrl','noise','ok','restarts','pos_rmse','pos_max','du_rms','alpha_mean','sat_share'});
writetable(Tb, fullfile(out, sprintf('extra_%s_%s.csv', cond, tag)));
fprintf('EXTRA_DONE %d rows\n', height(Tb));
end

% ---- one flight (common flight rules of d1_final_eval) ---------------------------------
function m = fly(ctrl, f, Nz, cfg, lqr, stu, conf, abl, mp, mpFF)
Ts = cfg.Ts; uh = cfg.uh; Xref = f.Xref; Uref = f.Uref; T = d1_case_len(Xref, cfg);
X = nan(12,T); U = nan(4,T); al = nan(1,T); nDiv = 0; nSat = 0;
x = Xref(:,1); s = d1_student_init(x, cfg); ws = [];
W = []; gate = 'blend';
if startsWith(ctrl, 'A1_'), W = abl(strcmp({abl.name}, ctrl(4:end))).W; gate = 'one';
elseif startsWith(ctrl, 'A_'), W = abl(strcmp({abl.name}, ctrl(3:end))).W;
elseif startsWith(ctrl, 'P_') || strcmp(ctrl, 'P'), W = stu.W;
    switch ctrl, case 'P_a1', gate = 'one'; case 'P_cS', gate = 'cS'; case 'P_gL', gate = 'gL';
        case 'P_c03', gate = 'c03'; case 'P_c05', gate = 'c05'; end
end
if any(strcmp(ctrl, {'MPC','MPCFF'})), ws.iA = false(size(mp_of(ctrl, mp, mpFF).bin)); end
for k = 1:T
    xm = x + Nz(:,k);                                   % measured state
    e = xm - Xref(:,k);
    phi = d1_student_feature(s, xm, k, Xref, Uref, cfg); % F_hat = phi(13:15) from measured states
    switch ctrl
        case 'LQR',    uraw = uh - lqr.K*e;
        case 'LQRFF',  uraw = Uref(:,k) - lqr.K*e;
        case 'LQRW',   [de, dT] = wind_comp(phi(13:15), cfg); uraw = uh + dT - lqr.K*(e - de);
        case 'LQRFFW', [de, dT] = wind_comp(phi(13:15), cfg); uraw = Uref(:,k) + dT - lqr.K*(e - de);
        case 'LQRFFW50', [de, dT] = wind_comp(0.5*phi(13:15), cfg); uraw = Uref(:,k) + dT - lqr.K*(e - de);
        case 'GFFW'
            a = d1_predict_logistic(conf.S, d1_cs_feature(e, phi).') * gl(conf, e, cfg); al(k) = a;
            [de, dT] = wind_comp(a*phi(13:15), cfg); uraw = Uref(:,k) + dT - lqr.K*(e - de);
        case {'MPC','MPCFF'}
            M = mp_of(ctrl, mp, mpFF);
            if strcmp(ctrl, 'MPCFF'), dur = Uref(:, k:k+M.N-1) - uh; else, dur = zeros(4, M.N); end
            [uraw, ws] = lmpc_solve(M, xm, Xref(:, k+1:k+M.N), dur, ws);
        otherwise                                         % student-based
            uB = d1_sat(uh - lqr.K*e, cfg); du = W*phi;
            if ~all(isfinite(du)), du = zeros(4,1); end
            switch gate
                case 'one', a = 1;
                case 'cS',  a = d1_predict_logistic(conf.S, d1_cs_feature(e, phi).');
                case 'gL',  a = gl(conf, e, cfg);
                case 'c03', a = 0.3;
                case 'c05', a = 0.5;
                otherwise,  a = d1_predict_logistic(conf.S, d1_cs_feature(e, phi).') * gl(conf, e, cfg);
            end
            al(k) = a; uraw = uB + a*du;
    end
    u = d1_sat(uraw, cfg); nSat = nSat + any(abs(u - uraw) > 1e-12);
    U(:,k) = u;
    [xNew, div] = d1_plant_step((k-1)*Ts, x, u, Ts, f.theta, f.ds);
    if div
        nDiv = nDiv + 1; x = Xref(:,k+1); s = d1_student_init(x, cfg);
        if ~isempty(ws), ws.iA(:) = false; end
    else
        s = d1_student_push(s, xm, u); x = xNew; X(:,k) = x;
    end
end
ep = d1_track_err(X, Xref(:, 2:T+1));
m.pos = sqrt(mean(ep.^2)); m.pmax = max(ep); m.nDiv = nDiv; m.ok = (nDiv == 0) && (m.pmax < 5);
dU = diff(U, 1, 2) ./ cfg.resHalf; m.duRms = sqrt(mean(dU(:).^2));
m.alpha = mean(al(isfinite(al))); m.sat = nSat / T;
end

function M = mp_of(ctrl, mp, mpFF)
if strcmp(ctrl, 'MPC'), M = mp; else, M = mpFF; end
end

function g = gl(conf, e, cfg)
c = d1_predict_logistic(conf.LQR, d1_conf_feature(e).');
g = min(max((cfg.cHigh - c)/(cfg.cHigh - cfg.cLow), 0), 1);
end

function [de, dT] = wind_comp(Fh, cfg)
% Analytic compensation of an estimated external force Fh (world frame) on the hover
% linearization (yaw = 0): v_x' = g*theta + F_x/m, v_y' = -g*phi + F_y/m, v_z' = dT/m + F_z/m.
% The force is cancelled by the attitude offset phi* = F_y/(m g), theta* = -F_x/(m g) and the
% thrust offset dT = -F_z. de is the shift of the LQR's attitude target (state error
% coordinates), dT the input offset. No learned quantity is involved.
m = cfg.plant.m; g = cfg.plant.g;
de = zeros(12,1); de(4) = Fh(2)/(m*g); de(5) = -Fh(1)/(m*g);
dT = [-Fh(3); 0; 0; 0];
end

% ---- feature-subset refits from the stored DAgger statistics -----------------------------
function abl = ablation_fits(D, stu, cfg)
% Data = the flights aggregated when the selected candidate was fitted (iterData iterations).
nfl = cfg.daggerCases * stu.iterData; st = D.stats(1:min(nfl, numel(D.stats)));
sets = {'full', 1:27; 'noF', [1:12 16:27]; 'noPrev', 1:19; 'noRef', 1:15; 'noE', 13:27; 'onlyF', 13:15};
abl = struct('name', {}, 'W', {});
for i = 1:size(sets, 1)
    keep = sets{i, 2}; sr = st;
    for c = 1:numel(sr), sr(c).G = st(c).G(keep, keep); sr(c).H = st(c).H(keep, :); end
    cr = cfg; cr.nPhi = numel(keep);
    fit = d1_ridge_fit(sr, cr);
    W = zeros(4, 27); W(:, keep) = fit.W;
    abl(end+1) = struct('name', sets{i, 1}, 'W', W); %#ok<AGROW>
    if i == 1
        fprintf('ABL full refit vs deployed W: max abs diff %.3g (lambda %.0e vs %.0e)\n', ...
            max(abs(W(:) - stu.W(:))), fit.lambda, stu.lambda);
    end
end
end

% ---- linear MPC of d1_final_eval, with an optional input reference ------------------------
function mp = lmpc_setup(cfg, lqr, N)
A = lqr.Ad; B = lqr.Bd; nx = 12; nu = 4;
Phi = zeros(nx*N, nx); Gam = zeros(nx*N, nu*N); Aj = eye(nx);
for j = 1:N
    Aj = A*Aj; Phi((j-1)*nx+(1:nx), :) = Aj;
    for i = 1:j
        Gam((j-1)*nx+(1:nx), (i-1)*nu+(1:nu)) = A^(j-i) * B;
    end
end
W = blkdiag(kron(eye(N-1), lqr.Q), lqr.P); Rb = kron(eye(N), lqr.R);
H = 2*(Gam.'*W*Gam + Rb); H = (H + H.')/2;
mp.N = N; mp.Phi = Phi; mp.GtW = 2*Gam.'*W; mp.Rb2 = 2*Rb; mp.Linv = inv(chol(H, 'lower'));
mp.Ain = [eye(nu*N); -eye(nu*N)]; mp.bin = [repmat(cfg.uHi - cfg.uh, N, 1); -repmat(cfg.uLo - cfg.uh, N, 1)];
mp.Aeq = zeros(0, nu*N); mp.beq = zeros(0, 1);
mp.opt = mpcActiveSetOptions; mp.opt.UseHessianAsInput = false;
mp.uh = cfg.uh; mp.cfg = cfg;
end

function [u, ws] = lmpc_solve(mp, x0, Rf, dur, ws)
% J = sum |x_j - r_j|_W^2 + sum |du_j - dur_j|_R^2, du = u - uh (dur = 0: the paper's MPC)
f = mp.GtW * (mp.Phi*x0 - Rf(:)) - mp.Rb2 * dur(:);
[dU, flag, iA] = mpcActiveSetSolver(mp.Linv, f, mp.Ain, mp.bin, mp.Aeq, mp.beq, ws.iA, mp.opt);
if flag > 0, ws.iA = iA; else, ws.iA = false(size(mp.bin)); end
u = mp.uh + dU(1:4);
end
