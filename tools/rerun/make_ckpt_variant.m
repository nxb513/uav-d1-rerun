function make_ckpt_variant(src, dst, mode)
%MAKE_CKPT_VARIANT Derived SAC checkpoint for the additional DAgger experiments: the teacher
% weights of d1_dagger_run / d1_final_eval are d1_action_to_QR(sac.mu), so a checkpoint whose
% sac.mu is replaced selects another teacher without touching the pipeline code.
%   mode 'best' : sac.mu = the sampled action with the highest reward in the replay buffer
%                 (the best of the candidates that the tuning stage itself evaluated)
%   mode 'zero' : sac.mu = 0 (exactly the base weights, no tuning), st.iter = 0
S = load(src); sac = S.sac; st = S.st; rngState = S.rngState; %#ok<NASGU>
switch mode
    case 'best'
        n = sac.buf.n; [r, j] = max(sac.buf.r(1:n)); a = sac.buf.a(:, j);
        fprintf('VARIANT best: sample %d of %d, reward %.4f, a = [%s], multipliers = [%s]\n', j, n, r, ...
            sprintf('%+.3f ', a), sprintf('%.3g ', 10.^a));
        sac.mu = dlarray(a);
    case 'zero'
        sac.mu = dlarray(zeros(size(extractdata(sac.mu)))); st.iter = 0;
        fprintf('VARIANT zero: a = 0\n');
    otherwise, error('mode');
end
d = fileparts(dst); if ~isfolder(d), mkdir(d); end
save(dst, 'sac', 'st', 'rngState', '-v7.3');
end
