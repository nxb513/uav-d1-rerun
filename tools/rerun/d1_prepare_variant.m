function d1_prepare_variant()
%D1_PREPARE_VARIANT Called before run_d1_joint_pipeline in CI. With D1_CKPT_SUFFIX=_best100 it
% creates checkpoint_seed<s>_best100.mat (teacher = best sampled weights of the tuning stage,
% make_ckpt_variant 'best') from the milestone of iteration D1_STOP_ITER; otherwise nothing.
if ~strcmp(getenv('D1_CKPT_SUFFIX'), '_best100'), return; end
cfg = d1_config();
dst = fullfile(cfg.runDir, sprintf('checkpoint_seed%d_best100.mat', cfg.seed));
if isfile(dst), return; end
src = fullfile(cfg.runDir, sprintf('checkpoint_seed%d_iter%04d.mat', cfg.seed, cfg.stopIter));
assert(isfile(src), 'd1_prepare_variant: missing %s', src);
make_ckpt_variant(src, dst, 'best');
end
