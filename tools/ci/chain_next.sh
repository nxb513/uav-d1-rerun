#!/usr/bin/env bash
# Continue a chain on GitHub after a d1-joint-pipeline job (input auto=1, ONE seed per run):
#   SAC not at stop_iter      -> same run again, resumed from this run
#   SAC at stop_iter          -> two DAgger runs: milestone teacher (_iter<stop>) and the best
#                                sampled weights of the tuning stage (_best100)
#   DAgger stopped at wall    -> same DAgger run again, resumed
#   DAgger done               -> final evaluation and extra evaluation of that student
# Every dispatch uses the ref of the current run, so one chain runs one code version.
# Environment: GH_TOKEN, REPO, REF, RUN_ID, SEED and the workflow inputs IN_*.
set -euo pipefail
s="$SEED"; d="results/d1_joint/seed$s"
ms=$(printf '_iter%04d' "$IN_STOP_ITER")
pipe() {
  gh workflow run d1-joint-pipeline.yml -R "$REPO" --ref "$REF" \
    -f wall_seconds="$IN_WALL" -f steps="$IN_STEPS" -f cases_per_eval="$IN_CASES" \
    -f seeds="[$s]" -f solver="$IN_SOLVER" -f random_qr="$IN_RQR" -f stop_iter="$IN_STOP_ITER" \
    -f wind="$IN_WIND" -f ckpt_every="$IN_CKPT_EVERY" -f workers="$IN_WORKERS" -f auto=1 \
    -f resume_run_id="$RUN_ID" "$@"
}
if [ "$IN_DAGGER" = "1" ]; then
  sfx="$IN_SUFFIX"
  if [ -f "$d/student_seed$s$sfx.mat" ]; then
    base=none
    if [ "$IN_RQR" = "0" ] && [ "$sfx" = "$ms" ]; then base="LQR,MPC"; fi
    chains=$(printf '[{"seed":%s,"rqr":%s,"run":"%s","suffix":"%s"}]' "$s" "$IN_RQR" "$RUN_ID" "$sfx")
    gh workflow run d1-final-eval.yml -R "$REPO" --ref "$REF" -f chains="$chains" -f base_ctrls="$base"
    gh workflow run d1-extra-eval.yml -R "$REPO" --ref "$REF" -f seed="$s" -f run="$RUN_ID" -f suffix="$sfx"
    echo "chain: DAgger $sfx done -> final and extra evaluation dispatched"
  else
    pipe -f dagger=1 -f ckpt_suffix="$sfx"
    echo "chain: DAgger $sfx resumed"
  fi
elif [ -f "$d/checkpoint_seed$s$ms.mat" ]; then
  pipe -f dagger=1 -f ckpt_suffix="$ms"
  pipe -f dagger=1 -f ckpt_suffix=_best100
  echo "chain: SAC reached $IN_STOP_ITER -> two DAgger runs dispatched"
else
  pipe
  echo "chain: SAC resumed"
fi
