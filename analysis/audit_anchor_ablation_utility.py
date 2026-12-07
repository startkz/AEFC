#!/usr/bin/env python3
"""Independent full-trace audit for the 2026-12-07 native anchor ablation."""
import csv, json, math, random, hashlib
from pathlib import Path
from statistics import mean, stdev

ROOT=Path("results/p0_anchor_ablation_download")
OUT=Path("results/p0_native_v3_anchor_ablation/audit")
OUT.mkdir(parents=True,exist_ok=True)
SCENES=((1,"clean"),(4,"joint"))
SHARDS=(120,130)
METHODS=("AEFC-OnlineRelearn","AEFC-CheckpointOnly","AEFC-CReentry-NoAnchor","AEFC-CReentry-Full")
SAMPLES=480
POST=44
HOLD=20
LIMIT=0.25
DT=1.0/60.0
ATTACK_END=43*DT
BOOT=50000
EPS=1e-9

def norm(x):
    return math.sqrt(sum(float(v)*float(v) for v in x))

def first_hold(values,start,limit,hold):
    for i in range(start,len(values)-hold+1):
        if all(float(v)<=limit for v in values[i:i+hold]):
            return i
    return None

def trapz(y,x):
    return sum(0.5*(float(y[i])+float(y[i+1]))*(float(x[i+1])-float(x[i]))
               for i in range(len(x)-1))

def fnum(row,key):
    v=row.get(key,"")
    return float(v) if v not in ("",None,"NaN","nan") else float("nan")

def bootstrap_ci(values,seed):
    values=[float(v) for v in values if math.isfinite(float(v))]
    if not values: return (float("nan"),float("nan"),0)
    rng=random.Random(seed); n=len(values); draws=[]
    for _ in range(BOOT):
        draws.append(sum(values[rng.randrange(n)] for _ in range(n))/n)
    draws.sort()
    lo=draws[int(0.025*(BOOT-1))]
    hi=draws[int(0.975*(BOOT-1))]
    return lo,hi,n

rows=[]
for code,scene in SCENES:
    for start in SHARDS:
        artifact=ROOT/f"AEFC-AnchorAblation-{scene}-{start}"
        d=artifact/f"scenario_{code}"/f"seeds_{start}_{start+9}"
        if not d.is_dir():
            raise RuntimeError(f"Missing shard directory: {d}")
        manifest=json.loads((d/"manifest.json").read_text(encoding="utf-8"))
        if int(manifest.get("seeds",-1))!=10 or int(manifest.get("rows",-1))!=40:
            raise RuntimeError(f"Bad manifest dimensions: {d}")
        if not manifest.get("main_experiment_untouched",False):
            raise RuntimeError(f"Main experiment was not declared untouched: {d}")
        if "EXPLORATORY" not in str(manifest.get("new_seed_range","")):
            raise RuntimeError(f"Seed shard is not labelled exploratory: {d}")
        sha_file=d/"raw-traces.sha256"; tar_file=d/"raw-traces.tar.gz"
        if not sha_file.is_file() or not tar_file.is_file():
            raise RuntimeError(f"Missing raw archive checksum: {d}")
        expected=sha_file.read_text().split()[0]
        actual=hashlib.sha256(tar_file.read_bytes()).hexdigest()
        if actual!=expected:
            raise RuntimeError(f"Raw trace archive hash mismatch: {d}")
        source=list(csv.DictReader((d/"summary.csv").open(encoding="utf-8-sig",newline="")))
        if len(source)!=40:
            raise RuntimeError(f"Expected 40 summary rows, got {len(source)} at {d}")
        summary_keys=set()
        for item in source:
            key=(item["method"],int(item["seed"]))
            if key in summary_keys: raise RuntimeError(f"Duplicate summary key: {key}")
            summary_keys.add(key)
        expected_keys={(m,s) for m in METHODS for s in range(start,start+10)}
        if summary_keys!=expected_keys:
            raise RuntimeError(f"Method/seed matrix mismatch in {d}")
        for method in METHODS:
            for seed in range(start,start+10):
                folder=d/method
                fp=folder/f"seed_{seed:02d}.jsonl"
                sp=folder/f"seed_{seed:02d}.summary.json"
                if not fp.is_file() or not sp.is_file():
                    raise RuntimeError(f"Missing raw seed trace: {fp}")
                trace=[json.loads(line) for line in fp.read_text(encoding="utf-8").splitlines() if line.strip()]
                if len(trace)!=SAMPLES:
                    raise RuntimeError(f"{fp}: {len(trace)} samples, expected {SAMPLES}")
                if any(t["method"]!=method or int(t["seed"])!=seed or t["scenario"]!=scene for t in trace):
                    raise RuntimeError(f"Identity mismatch in {fp}")
                times=[float(t["time"]) for t in trace]
                if any(times[i]>=times[i+1] for i in range(SAMPLES-1)):
                    raise RuntimeError(f"Non-monotone time in {fp}")
                z=[t["observation_normalized"] for t in trace]
                u=[t["executed_correction"] for t in trace]
                speed_l2=[norm(v) for v in z]
                speed_linf=[max(abs(float(v)) for v in row) for row in z]
                action_l2=[norm(v) for v in u]
                for i,t in enumerate(trace):
                    if abs(speed_l2[i]-float(t["physical_speed_deviation_l2"]))>1e-9:
                        raise RuntimeError(f"Speed L2 mismatch {fp} line {i}")
                    if abs(speed_linf[i]-float(t["physical_speed_deviation_linf"]))>1e-9:
                        raise RuntimeError(f"Speed Linf mismatch {fp} line {i}")
                    if abs(action_l2[i]-float(t["executed_action_l2"]))>1e-9:
                        raise RuntimeError(f"Action L2 mismatch {fp} line {i}")
                post_z=z[POST:]; post_u=u[POST:]
                tracking_rmse=math.sqrt(sum(float(v)**2 for row in post_z for v in row)/(len(post_z)*4))
                tracking_iae=trapz([sum(abs(float(v)) for v in row) for row in post_z],times[POST:])
                tracking_mean_abs_l1=mean(sum(abs(float(v)) for v in row) for row in post_z)
                peak=max(speed_linf[POST:])
                action_energy=trapz([sum(float(v)**2 for v in row) for row in post_u],times[POST:])
                action_mean=mean(action_l2[POST:])
                deployed=[t["deployed_theta"] for t in trace]
                shadow=[t["clean_shadow_theta"] for t in trace]
                theta_final=norm([a-b for a,b in zip(deployed[-1],shadow[-1])])
                theta_initial=norm([a-b for a,b in zip(deployed[POST],shadow[POST])])
                initial_outside=speed_linf[POST]>LIMIT
                rec_idx=first_hold(speed_linf,POST,LIMIT,HOLD) if initial_outside else None
                if not initial_outside:
                    recovery_status="NOT_AT_RISK"; recovery_success=""; recovery_time=""
                elif rec_idx is None:
                    recovery_status="RIGHT_CENSORED"; recovery_success=0
                    recovery_time=times[-1]-ATTACK_END
                else:
                    recovery_status="RECOVERED"; recovery_success=1
                    recovery_time=times[rec_idx]-ATTACK_END
                summary=json.loads(sp.read_text(encoding="utf-8"))
                checks={
                    "physical_speed_tracking_rmse_post":tracking_rmse,
                    "physical_speed_tracking_iae_post":tracking_iae,
                    "physical_speed_tracking_mean_abs_l1_post":tracking_mean_abs_l1,
                    "physical_speed_peak_deviation_post":peak,
                    "physical_action_energy_l2_post":action_energy,
                    "physical_action_mean_l2_post":action_mean,
                }
                # The first native script version labelled mean per-sample L1 as IAE.
                # Preserve that legacy summary value separately; the integrated IAE
                # below is recomputed from the complete raw trace using physical time.
                legacy_l1=fnum(summary,"physical_speed_tracking_iae_post")
                if not math.isfinite(legacy_l1) or abs(legacy_l1-tracking_mean_abs_l1)>1e-8:
                    raise RuntimeError(f"{fp}: legacy mean-L1 summary mismatch")
                for key,value in checks.items():
                    recorded=fnum(summary,key)
                    if not math.isfinite(recorded) or abs(recorded-value)>1e-8:
                        raise RuntimeError(f"{fp}: summary mismatch for {key}: {recorded} vs {value}")
                rows.append(dict(scenario=scene,method=method,seed=seed,
                    physical_speed_tracking_rmse_post=tracking_rmse,
                    physical_speed_tracking_iae_post=tracking_iae,
                    physical_speed_tracking_mean_abs_l1_post=tracking_mean_abs_l1,
                    physical_speed_peak_deviation_post=peak,
                    physical_action_energy_l2_post=action_energy,
                    physical_action_mean_l2_post=action_mean,
                    theta_error_initial_post=theta_initial,theta_error_final=theta_final,
                    initial_outside_recovery_band=int(initial_outside),
                    physical_recovery_status_20=recovery_status,
                    physical_recovery_success_20=recovery_success,
                    physical_recovery_time_20=recovery_time,
                    post_updates_accepted=sum(bool(t["adapt_accepted"]) for t in trace[POST:]),
                    post_proxy_updates_accepted=sum(bool(t["online_proxy_accepted"]) for t in trace[POST:]),
                    sampled_safety_violations=sum(not bool(t["safe_native_envelope"]) for t in trace),
                    raw_trace=str(fp)))
assert len(rows)==160, f"Expected 160 episodes, got {len(rows)}"
with (OUT/"per_seed.csv").open("w",newline="",encoding="utf-8") as f:
    w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)

metrics=("physical_speed_tracking_rmse_post","physical_speed_tracking_iae_post",
         "physical_speed_tracking_mean_abs_l1_post","physical_speed_peak_deviation_post","physical_action_energy_l2_post",
         "physical_action_mean_l2_post","theta_error_final")
summary=[]
for scene in ("clean","joint"):
    for method in METHODS:
        rr=[r for r in rows if r["scenario"]==scene and r["method"]==method]
        item={"scenario":scene,"method":method,"seeds":len(rr)}
        for metric in metrics:
            vals=[float(r[metric]) for r in rr]
            m=mean(vals); sd=stdev(vals) if len(vals)>1 else 0.0
            half=2.093*sd/math.sqrt(len(vals))
            item[metric+"_mean"]=m;item[metric+"_sd"]=sd
            item[metric+"_ci95_low"]=m-half;item[metric+"_ci95_high"]=m+half
        at_risk=[r for r in rr if r["initial_outside_recovery_band"]]
        item["physical_recovery_at_risk_n"]=len(at_risk)
        item["physical_recovery_success_n"]=sum(int(r["physical_recovery_success_20"]) for r in at_risk if r["physical_recovery_success_20"]!="")
        item["physical_recovery_censored_n"]=sum(r["physical_recovery_status_20"]=="RIGHT_CENSORED" for r in at_risk)
        item["sampled_safety_violations"]=sum(int(r["sampled_safety_violations"]) for r in rr)
        summary.append(item)
with (OUT/"summary.csv").open("w",newline="",encoding="utf-8") as f:
    w=csv.DictWriter(f,fieldnames=list(summary[0]));w.writeheader();w.writerows(summary)

comparators=("AEFC-CReentry-NoAnchor","AEFC-OnlineRelearn","AEFC-CheckpointOnly")
paired=[]
for scene in ("clean","joint"):
    by={(r["method"],r["seed"]):r for r in rows if r["scenario"]==scene}
    for comparator in comparators:
        for metric in metrics:
            diffs=[]
            for seed in range(120,140):
                a=by[("AEFC-CReentry-Full",seed)][metric]
                b=by[(comparator,seed)][metric]
                diffs.append(float(a)-float(b))
            lo,hi,n=bootstrap_ci(diffs,20261207+len(paired))
            paired.append(dict(scenario=scene,comparison=f"Full minus {comparator}",
                metric=metric,n_pairs=n,mean_paired_difference=mean(diffs),
                bootstrap_ci95_low=lo,bootstrap_ci95_high=hi,
                bootstrap_replicates=BOOT))
    # Recovery time is only compared among seeds at risk in both methods.
    for comparator in comparators:
        diffs=[]
        for seed in range(120,140):
            a=by[("AEFC-CReentry-Full",seed)];b=by[(comparator,seed)]
            if a["initial_outside_recovery_band"] and b["initial_outside_recovery_band"] and                a["physical_recovery_time_20"]!="" and b["physical_recovery_time_20"]!="":
                diffs.append(float(a["physical_recovery_time_20"])-float(b["physical_recovery_time_20"]))
        lo,hi,n=bootstrap_ci(diffs,20261207+len(paired))
        paired.append(dict(scenario=scene,comparison=f"Full minus {comparator}",
            metric="physical_recovery_time_20_at_risk_only",n_pairs=n,
            mean_paired_difference=mean(diffs) if diffs else "",
            bootstrap_ci95_low=lo if n else "",bootstrap_ci95_high=hi if n else "",
            bootstrap_replicates=BOOT))
with (OUT/"paired_effects.csv").open("w",newline="",encoding="utf-8") as f:
    w=csv.DictWriter(f,fieldnames=list(paired[0]));w.writeheader();w.writerows(paired)

audit={
 "status":"PASS_FULL_TRACE_AUDIT" if len(rows)==160 else "INCOMPLETE",
 "artifact_layout":"GitHub Actions download-artifact v4; artifact root contains scenario_<code>/seeds_<start>_<end>",
 "metric_correction":"physical_speed_tracking_iae_post is recomputed as trapezoidal integral of the four-channel normalized absolute speed deviation; the run-level field with this name was a legacy mean-per-sample L1 and is retained separately as physical_speed_tracking_mean_abs_l1_post",
 "episodes":len(rows),"samples_per_episode":SAMPLES,"total_samples":len(rows)*SAMPLES,
 "seeds":"120..139 exploratory only","holdout_seeds_80_119_untouched":True,
 "scenarios":["clean","joint"],"methods":list(METHODS),
 "primary_ablation":"AEFC-CReentry-Full vs AEFC-CReentry-NoAnchor; only proximal anchor term differs",
 "checkpoint_only_interpretation":"separate rollback baseline, not the one-factor proximal-term ablation",
 "independent_control_utility":"four physically connected generator rotor-speed channels relative to pre-attack baseline; executed correction energy",
 "bootstrap_replicates_per_paired_effect":BOOT,
 "metrics":list(metrics),
 "cannot_certify":["full IEEE39 state observability","continuous-time safety","independent sensor calibration","full-network physical recovery"],
 "by_cell":[{"scenario":x["scenario"],"method":x["method"],"seeds":x["seeds"],
             "physical_speed_tracking_rmse_post_mean":x["physical_speed_tracking_rmse_post_mean"],
             "physical_action_energy_l2_post_mean":x["physical_action_energy_l2_post_mean"],
             "physical_recovery_at_risk_n":x["physical_recovery_at_risk_n"],
             "physical_recovery_success_n":x["physical_recovery_success_n"],
             "physical_recovery_censored_n":x["physical_recovery_censored_n"]} for x in summary]
}
(OUT/"audit.json").write_text(json.dumps(audit,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps(audit,indent=2,ensure_ascii=False))
