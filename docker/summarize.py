#!/usr/bin/env python3
"""Summarise salon_eval_node.py JSON logs: prequential roughness-prediction error over time
(GP online learning vs running-mean-of-past-labels baseline) and buffer diversity (Table I metric:
average pairwise distance between buffer samples)."""
import json, sys
import numpy as np

def stats(path):
    d = json.load(open(path))
    r = [x for x in d["records"]]
    out = {"file": path, "fifo": d["fifo"], "n_samples": len(r), "n_maps": d["n_maps"]}
    if not r:
        return out, d
    t = np.array([x["t"] for x in r]); y = np.array([x["label"] for x in r])
    ok = np.array([x["gp"] is not None and x["mean_past"] is not None for x in r])
    gp = np.array([x["gp"] if x["gp"] is not None else np.nan for x in r])
    mp = np.array([x["mean_past"] if x["mean_past"] is not None else np.nan for x in r])
    out["duration_s"] = float(t.max())
    out["label_mean"] = float(y.mean()); out["label_std"] = float(y.std())
    windows = [(0, 10), (10, 20), (20, 30), (30, 45), (45, 60), (60, 90), (90, 1e9)]
    rows = []
    for a, b in windows:
        m = ok & (t >= a) & (t < b)
        if m.sum() < 3:
            continue
        rows.append(dict(win="%d-%s s" % (a, "end" if b > 1e8 else int(b)), n=int(m.sum()),
                         mae_gp=float(np.abs(gp[m] - y[m]).mean()),
                         mae_mean=float(np.abs(mp[m] - y[m]).mean()),
                         corr_gp=float(np.corrcoef(gp[m], y[m])[0, 1]) if y[m].std() > 0 else float("nan")))
    out["windows"] = rows
    m = ok
    if m.sum() >= 3:
        out["mae_gp_all"] = float(np.abs(gp[m] - y[m]).mean())
        out["mae_mean_all"] = float(np.abs(mp[m] - y[m]).mean())
        out["corr_gp_all"] = float(np.corrcoef(gp[m], y[m])[0, 1])
    first = t[ok]
    out["first_prediction_s"] = float(first.min()) if first.size else None
    buf = np.array(d["buffer"])
    if len(buf) > 2:
        x = buf[:, :-1]  # VLAD features (/residual_max) + speed; label column excluded
        dist = np.sqrt(((x[:, None, :] - x[None, :, :]) ** 2).sum(-1))
        out["buffer_n"] = len(buf)
        out["buffer_pairwise_dist"] = float(dist[np.triu_indices(len(buf), 1)].mean())
    return out, d

if __name__ == "__main__":
    ok_all = True
    for p in sys.argv[1:]:
        s, _ = stats(p)
        print("[summary] %s fifo=%s samples=%d maps=%d" % (p, s["fifo"], s["n_samples"], s["n_maps"]))
        for w in s.get("windows", []):
            print("[summary]   %-9s n=%3d  MAE GP=%.4f  MAE running-mean=%.4f  corr GP=%.3f" %
                  (w["win"], w["n"], w["mae_gp"], w["mae_mean"], w["corr_gp"]))
        for k in ("label_mean", "label_std", "mae_gp_all", "mae_mean_all", "corr_gp_all", "first_prediction_s",
                  "buffer_n", "buffer_pairwise_dist"):
            if k in s:
                print("[summary]   %s = %s" % (k, s[k]))
        ok_all &= s["n_maps"] > 0 and s["n_samples"] > 30 and "mae_gp_all" in s
    print("[demo] RESULT: %s" % ("PASS" if ok_all else "FAIL"))
