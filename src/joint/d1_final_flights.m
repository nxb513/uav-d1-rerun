function F = d1_final_flights(cfg, cond)
%D1_FINAL_FLIGHTS The flights of the final evaluation (moved unchanged out of
% experiments/d1_final_eval.m so that d1_extra_eval.m flies exactly the same flights):
% references x plants x measured-wind series of condition cond ('train' | 'ood').
% D1_WIND_DIR = folder with the nf_*.csv / swuf_*.csv force series.
D = getenv('D1_WIND_DIR');
fl = [dir(fullfile(D, 'nf_*.csv')); dir(fullfile(D, 'swuf_*.csv'))];
assert(~isempty(fl), 'd1_final_eval:nowind', 'no wind series in %s', D);
W = cell(1, numel(fl)); wn = cell(1, numel(fl));
for j = 1:numel(fl)
    Tb = readtable(fullfile(D, fl(j).name)); W{j} = make_wind_ds(Tb.t, [Tb.Fx, Tb.Fy, Tb.Fz]);
    [~, wn{j}] = fileparts(fl(j).name);
end
pc = step1_plant_config(); nom = cfg.plant.nominal;
refs = struct('Xref',{},'Uref',{},'family',{},'level',{},'id',{});
if strcmp(cond, 'train')
    cases = d1_train_cases(cfg); lv = {[4 2], [8 5], [12 9]};
    for i = 1:numel(cases)
        tk = regexp(cases(i).groupId, '^([^|]+)\|v([\d.]+)\|a([\d.]+)', 'tokens', 'once');
        va = [str2double(tk{2}), str2double(tk{3})];
        if any(cellfun(@(q) isequal(q, va), lv))
            refs(end+1) = struct('Xref', cases(i).Xref, 'Uref', cases(i).Uref, 'family', tk{1}, ...
                'level', sprintf('v%g/a%g', va), 'id', cases(i).groupId); %#ok<AGROW>
        end
    end
    plants = quad_sample_uncertainty(pc, 5, 'train', pc.uncertainty.defaultSeed, 'lhs'); hardest = 'v12/a9';
elseif strcmp(cond, 'ood')
    ref = targeted_lqr_weak_config().reference;
    o = make_ood_refs(cfg, ref, nom, ref.candidateOodSpeedAnchors, 9.0);
    for i = 1:numel(o)
        tk = regexp(o(i).groupId, '^([^|]+)\|v([\d.]+)\|a([\d.]+)', 'tokens', 'once');
        refs(end+1) = struct('Xref', o(i).Xref, 'Uref', o(i).Uref, 'family', tk{1}, ...
            'level', sprintf('v%s/a%s', tk{2}, tk{3}), 'id', o(i).groupId); %#ok<AGROW>
    end
    plants = quad_sample_uncertainty(pc, 5, 'ood', pc.uncertainty.defaultSeed, 'lhs'); hardest = 'v16/a9';
else
    error('d1_final_eval:cond', 'D1_COND must be train or ood');
end
F = struct('id',{},'family',{},'level',{},'ref',{},'plant',{},'wind',{},'rep',{},'Xref',{},'Uref',{},'theta',{},'ds',{});
q = 0;
for r = 1:numel(refs)
    for p = 1:numel(plants)
        q = q + 1;
        for j = 1:2
            w = mod(2*(q-1) + j - 1, numel(W)) + 1;
            F(end+1) = struct('id', sprintf('%s p%d %s', refs(r).id, p, wn{w}), 'family', refs(r).family, ...
                'level', refs(r).level, 'ref', refs(r).id, 'plant', sprintf('p%d', p), 'wind', wn{w}, ...
                'rep', strcmp(refs(r).level, hardest) && p == 1 && j == 1, ...
                'Xref', refs(r).Xref, 'Uref', refs(r).Uref, 'theta', plants(p), 'ds', W{w}); %#ok<AGROW>
        end
    end
end
end

function out = make_ood_refs(cfg, ref, theta, speeds, accel)
out = struct('Xref',{},'Uref',{},'groupId',{}); idx = 0;
for fi = 1:numel(ref.families)
    for si = 1:numel(speeds)
        idx = idx + 1; rng(770000 + idx, 'twister');
        gid = sprintf('%s|v%g|a%g|OOD', ref.families{fi}, speeds(si), accel);
        try
            opt = quad_sample_targeted_reference_options(ref.families{fi}, ref, speeds(si), accel);
            [Xref, ~, Uref] = quad_targeted_reference_trajectory(ref.families{fi}, cfg.Ts, cfg.stepsPerCase, opt, theta);
            if all(isfinite(Xref(:)))
                out(end+1) = struct('Xref', Xref, 'Uref', Uref, 'groupId', gid); %#ok<AGROW>
            else
                fprintf('OODREF_FAIL %s non-finite\n', gid);
            end
        catch ME
            fprintf('OODREF_FAIL %s %s\n', gid, ME.message);
        end
    end
end
end

function ds = make_wind_ds(tt, FF)
% world-frame external force, linear interpolation in time (held constant past the ends)
Gx = griddedInterpolant(tt, FF(:,1), 'linear', 'nearest');
Gy = griddedInterpolant(tt, FF(:,2), 'linear', 'nearest');
Gz = griddedInterpolant(tt, FF(:,3), 'linear', 'nearest');
ds = @(t, x, u, th) struct('force', [Gx(t); Gy(t); Gz(t)], 'torque', zeros(3,1));
end

