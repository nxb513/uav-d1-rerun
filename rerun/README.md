# Re-run of the D1 pipeline

This repository is a copy of the D1 code (base commit `844e504`) used for an independent
re-run on GitHub Actions. It differs from the base in the following points only.

## Code fixes

1. `src/joint/d1_train_cases.m`: the reference bank reseeds the global random stream for every
   case and did not restore it, so every later draw of the tuning stage (network
   initialization, exploration, case indices, winds, minibatches) was the same for every chain
   seed. The caller's stream is now saved and restored.
2. `src/joint/d1_consolidate.m`: the soft label of the confidence `c_S` at step `k` used the
   position errors `pe(k-H+1:k)`, which include the error of the state after step `k`. It now
   uses the past `H` errors `pe(k-H:k-1)`.

`src/joint/d1_final_flights.m` holds the flight builder moved unchanged out of
`experiments/d1_final_eval.m`, so that both evaluation scripts fly the same flights.

## Chains on GitHub

`d1-joint-pipeline.yml` with `auto=1` continues a chain without a local machine
(`tools/ci/chain_next.sh`): tuning until `stop_iter`, DAgger on the milestone teacher
(`_iter0100`) and on the best sampled weights of the tuning stage (`_best100`,
`tools/rerun/make_ckpt_variant.m`), then `d1-final-eval.yml` and `d1-extra-eval.yml`.
All runs of a chain use the tag they were started from.

## Additional experiments (`experiments/d1_extra_eval.m`)

Teacher-free controllers on the flights of the final evaluation: LQR with the flat
feed-forward of the reference, an analytic wind compensation from the force estimate, the
linear MPC with an input reference, the student with other gates (none, `c_S` only, `g_L` only,
constant), ridge refits on feature subsets from the stored DAgger statistics, and Gaussian
measurement noise on the state seen by every controller. Tables:
`tools/rerun/analyze_extra.py`.
