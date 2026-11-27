#!/usr/bin/env python3
"""Tables for the additional experiments (experiments/d1_extra_eval.m).

Usage: analyze_extra.py <dir with extra_*.csv> [--ref LQR]

Per condition, tag and noise scale, for every controller:
  completed flights, restarts, median capped position RMSE over ALL flights,
  median per-flight ratio to the reference controller on the same flight and noise
  (95 % interval by a cluster bootstrap that resamples REFERENCES, since flights that share a
  reference are not independent), and the number of flights with a lower RMSE than each of
  LQR, LQRFF and LQRFFW.
"""
import glob, os, sys
import numpy as np, pandas as pd

RNG = np.random.default_rng(20261127)


def boot_median_ratio(d, n=2000):
    """d: frame with columns ref (cluster id) and ratio."""
    groups = [g['ratio'].to_numpy() for _, g in d.groupby('ref')]
    k = len(groups); out = np.empty(n)
    for b in range(n):
        pick = RNG.integers(0, k, k)
        out[b] = np.median(np.concatenate([groups[i] for i in pick]))
    return np.percentile(out, [2.5, 97.5])


def main(path, ref='LQR'):
    df = pd.concat([pd.read_csv(f) for f in sorted(glob.glob(os.path.join(path, 'extra_*.csv')))],
                   ignore_index=True)
    base = df[df.tag == df.tag.iloc[0]] if False else df
    for (cond, noise), g in df.groupby(['cond', 'noise']):
        # baselines are flown once (first tag that has them); reuse them for every tag
        piv = {}
        for c in ('LQR', 'LQRFF', 'LQRFFW'):
            b = g[g.ctrl == c].drop_duplicates('flight').set_index('flight').pos_rmse
            if len(b): piv[c] = b
        print(f'\n### {cond}, noise scale {noise:g}  ({g.flight.nunique()} flights)\n')
        print('| tag | controller | completed | restarts | median RMSE [m] | median ratio to %s [95%% CI] | '
              '< LQR | < LQRFF | < LQRFFW | mean alpha | saturated steps |' % ref)
        print('|---|---|---|---|---|---|---|---|---|---|---|')
        for (tag, ctrl), h in g.groupby(['tag', 'ctrl'], sort=False):
            h = h.drop_duplicates('flight').set_index('flight')
            cells = []
            for c in ('LQR', 'LQRFF', 'LQRFFW'):
                if c in piv and c != ctrl:
                    j = h.index.intersection(piv[c].index)
                    cells.append(f'{int((h.pos_rmse[j] < piv[c][j]).sum())}/{len(j)}')
                else:
                    cells.append('-')
            if ref in piv and ctrl != ref:
                j = h.index.intersection(piv[ref].index)
                d = pd.DataFrame({'ref': h.ref[j], 'ratio': h.pos_rmse[j] / piv[ref][j]})
                lo, hi = boot_median_ratio(d)
                rt = f'{d.ratio.median():.3f} [{lo:.3f}, {hi:.3f}]'
            else:
                rt = '-'
            al = '-' if h.alpha_mean.isna().all() else f'{h.alpha_mean.mean():.3f}'
            print(f'| {tag} | {ctrl} | {int(h.ok.sum())}/{len(h)} | {int(h.restarts.sum())} | '
                  f'{h.pos_rmse.median():.3f} | {rt} | {cells[0]} | {cells[1]} | {cells[2]} | {al} | '
                  f'{h.sat_share.mean():.3f} |')


if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if not x.startswith('--')]
    ref = sys.argv[sys.argv.index('--ref') + 1] if '--ref' in sys.argv else 'LQR'
    if '--ref' in sys.argv: a = [x for x in a if x != ref]
    main(a[0], ref)
