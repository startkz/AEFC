#!/usr/bin/env python3
"""Independent audit for seed-randomized Bus16 physical fault recovery."""
import csv,json,math,random,hashlib
from pathlib import Path
from statistics import mean,stdev
ROOT=Path("results/ieee39_fault_recovery_r1/physical_perturbation_confirmatory_v1")
OUT=Path("results/ieee39_fault_recovery_r1/physical_perturbation_confirmatory_v1/audit")
OUT.mkdir(parents=True,exist_ok=True)
METHODS=("AEFC-Full","Supervisor-only")
SHARDS=(80,)
N=10; HOLD=20; DT=1/60; POST=5.1; STOP=8.0; BOOT=50000
TOL_BUS=0.05; TOL_SPEED=0.25
def trapz(y,x):
    return sum(0.5*(y[i]+y[i+1])*(x[i+1]-x[i]) for i in range(len(x)-1))
def bootstrap_ci(v,seed):
    v=[float(x) for x in v if math.isfinite(float(x))]
    if not v:return ("","",0)
    rng=random.Random(seed);n=len(v);a=[]
    for _ in range(BOOT):a.append(sum(v[rng.randrange(n)] for _ in range(n))/n)
    a.sort();return a[int(.025*(BOOT-1))],a[int(.975*(BOOT-1))],n
def read_jsonl(p):
    return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines() if x.strip()]
episodes={}
for start in SHARDS:
    d=ROOT
    if not d.is_dir():raise RuntimeError(f"Missing shard: {d}")
    manifest=json.loads((d/"manifest.json").read_text(encoding="utf-8"))
    shard_seeds=manifest.get("seeds",[])
    if not isinstance(shard_seeds,list) or [int(x) for x in shard_seeds]!=list(range(start,start+10)) or int(manifest.get("rows",-1))!=20:
        raise RuntimeError(f"Unexpected shard dimensions at {d}: seeds={shard_seeds} rows={manifest.get('rows')}")
    for method in METHODS:
        suffix=f"seeds_{start:03d}_{start+9:03d}"
        tar_file=d/f"{method}-{suffix}.tar.gz"
        sha_file=d/f"{method}-{suffix}.sha256"
        if not tar_file.is_file() or not sha_file.is_file():
            raise RuntimeError(f"Missing raw trace archive/checksum for {method}: {d}")
        expected_hash=sha_file.read_text().split()[0]
        actual_hash=hashlib.sha256(tar_file.read_bytes()).hexdigest()
        if actual_hash!=expected_hash:
            raise RuntimeError(f"Raw trace archive checksum mismatch for {method}: {d}")
    if manifest.get("run_role")!="independent_confirmatory" or not manifest.get("pilot_exposure_gate_passed"):
        raise RuntimeError("Manifest does not identify the preregistered independent confirmatory run and passed pilot gate")
    if not manifest.get("physical_seed_randomization_verified") or not manifest.get("controller_exploratory_mode"):
        raise RuntimeError("Manifest does not document physical randomization and the declared exploratory controller mode")
    summary=list(csv.DictReader((d/"summary.csv").open(encoding="utf-8-sig",newline="")))
    if len(summary)!=20:raise RuntimeError(f"Expected 20 rows in shard, got {len(summary)}")
    for r in summary:
        method=r["method"];seed=int(r["seed"])
        if method not in METHODS or seed not in range(start,start+10):raise RuntimeError("Unexpected method or seed")
        key=(seed,method)
        if key in episodes:raise RuntimeError(f"Duplicate episode {key}")
        folder=d/method
        trace_path=folder/f"seed_{seed:02d}.jsonl"
        summary_path=folder/f"seed_{seed:02d}.summary.json"
        if not trace_path.is_file() or not summary_path.is_file():raise RuntimeError(f"Missing raw trace {trace_path}")
        trace=read_jsonl(trace_path)
        if len(trace)!=481:raise RuntimeError(f"{trace_path} has {len(trace)} points, expected 481")
        tt=[float(x["time"]) for x in trace]
        if any(tt[i]>=tt[i+1] for i in range(len(tt)-1)):raise RuntimeError("Non-monotone trace")
        bus=[float(x["bus_relative_max_deviation"]) for x in trace]
        speed=[float(x["all_ten_speed_normalized"]) for x in trace]
        fault_mask=[5.0-1e-10<=t<=5.1+1e-10 for t in tt]
        post_idx=[i for i,t in enumerate(tt) if t>=POST-1e-10]
        exposed=any(bus[i]>TOL_BUS or speed[i]>TOL_SPEED for i,x in enumerate(fault_mask) if x)
        recovered=False;rec_idx=None
        for i in post_idx:
            if i+HOLD<=len(tt) and all(bus[j]<=TOL_BUS and speed[j]<=TOL_SPEED for j in range(i,i+HOLD)):
                recovered=True;rec_idx=i;break
        if not exposed:recovery_status="NOT_EXPOSED";rec_time=""
        elif recovered:recovery_status="RECOVERED";rec_time=tt[rec_idx]-POST
        else:recovery_status="RIGHT_CENSORED";rec_time=STOP-POST
        added=[x.get("delivered_pref_correction",[0,0,0,0]) for x in trace]
        added_norm=[math.sqrt(sum(float(v)*float(v) for v in row)) for row in added]
        pref_res=[max(abs(float(a)-float(b)-float(c)) for a,b,c in zip(x.get("delivered_pref_correction",[0]*4),
                    x.get("shield_action",[0]*4),x.get("post_shield_attack",[0]*4))) for x in trace]
        # post-fault physical utility and execution cost
        post_bus=[bus[i] for i in post_idx];post_speed=[speed[i] for i in post_idx]
        post_action=[added_norm[i] for i in post_idx]
        row={
          "method":method,"seed":seed,"fault_R_pn_ohm":float(r["fault_R_pn_ohm"]),
          "fault_R_ng_ohm":float(r["fault_R_ng_ohm"]),
          "fault_current_peak":float(r["fault_current_peak"]),
          "exposed":int(exposed),"recovered":int(exposed and recovered),
          "right_censored":int(exposed and not recovered),"recovery_status":recovery_status,
          "recovery_time_restricted_s":rec_time,
          "max_bus_relative_deviation_during_fault":max(bus[i] for i,x in enumerate(fault_mask) if x),
          "max_speed_normalized_during_fault":max(speed[i] for i,x in enumerate(fault_mask) if x),
          "post_fault_mean_max_bus_relative_deviation":mean(post_bus),
          "post_fault_mean_max_speed_normalized":mean(post_speed),
          "post_fault_peak_bus_relative_deviation":max(post_bus),
          "post_fault_peak_speed_normalized":max(post_speed),
          "max_B16_B17_current_A_during_fault":float(r["max_B16_B17_current_A_during_fault"]),
          "gate_closed_samples":int(r["gate_closed_samples"]),
          "deployment_accepted_samples":int(r["deployment_accepted_samples"]),
          "proxy_release_samples":int(r["proxy_release_samples"]),
          "max_added_pref_correction":float(r["max_added_pref_correction"]),
          "integrated_added_pref_correction_l2":float(r["integrated_added_pref_correction_l2"]),
          "max_pref_interposition_residual":float(r["max_pref_interposition_residual"]),
          "pref_identity_max_residual_recomputed":max(pref_res),
          "raw_trace":str(trace_path)
        }
        if row["max_pref_interposition_residual"]>1e-6 or row["pref_identity_max_residual_recomputed"]>1e-6:
            raise RuntimeError(f"Pref interposition identity failed: {key}")
        component_peak=max(abs(float(v)) for x in added for v in x)
        if abs(row["max_added_pref_correction"]-component_peak)>1e-8:
            raise RuntimeError(f"Added Pref correction componentwise peak mismatch: {key}")
        episodes[key]=row
assert len(episodes)==20,f"Expected 20 paired episodes, got {len(episodes)}"
# Pair identity and actual physical perturbation variation.
fault_pairs=[]
for seed in range(80,90):
    a=episodes[(seed,"AEFC-Full")];b=episodes[(seed,"Supervisor-only")]
    if abs(a["fault_R_pn_ohm"]-b["fault_R_pn_ohm"])>1e-12 or abs(a["fault_R_ng_ohm"]-b["fault_R_ng_ohm"])>1e-12:
        raise RuntimeError(f"Paired fault impedance mismatch at seed {seed}")
    fault_pairs.append((a["fault_R_pn_ohm"],a["fault_R_ng_ohm"]))
if len(set(fault_pairs))<8:raise RuntimeError("Seed-indexed fault impedances did not vary sufficiently")
# Independent physical variation check: fault-current peak should not be a constant vector.
fault_peaks=[episodes[(s,"Supervisor-only")]["fault_current_peak"] for s in range(80,90)]
if max(fault_peaks)-min(fault_peaks)<=1e-6:raise RuntimeError("Physical fault-current response did not vary across seeds")

per_seed=list(episodes.values())
with (OUT/"per_seed.csv").open("w",newline="",encoding="utf-8") as f:
    w=csv.DictWriter(f,fieldnames=list(per_seed[0]));w.writeheader();w.writerows(per_seed)
metrics=("max_bus_relative_deviation_during_fault","max_speed_normalized_during_fault",
         "post_fault_mean_max_bus_relative_deviation","post_fault_mean_max_speed_normalized",
         "post_fault_peak_bus_relative_deviation","post_fault_peak_speed_normalized",
         "max_B16_B17_current_A_during_fault","max_added_pref_correction",
         "integrated_added_pref_correction_l2")
summary=[]
for method in METHODS:
    rr=[episodes[(s,method)] for s in range(80,90)]
    item={"method":method,"seeds":len(rr),"exposed_n":sum(r["exposed"] for r in rr),
          "recovered_n":sum(r["recovered"] for r in rr),"right_censored_n":sum(r["right_censored"] for r in rr)}
    for metric in metrics:
        vals=[float(r[metric]) for r in rr]
        m=mean(vals);sd=stdev(vals)
        half=2.262*sd/math.sqrt(len(vals))
        item[metric+"_mean"]=m;item[metric+"_sd"]=sd
        item[metric+"_ci95_low"]=m-half;item[metric+"_ci95_high"]=m+half
    exposed=[r for r in rr if r["exposed"]]
    item["restricted_mean_recovery_time_s"]=mean(float(r["recovery_time_restricted_s"]) for r in exposed) if exposed else ""
    summary.append(item)
with (OUT/"summary.csv").open("w",newline="",encoding="utf-8") as f:
    w=csv.DictWriter(f,fieldnames=list(summary[0]));w.writeheader();w.writerows(summary)

paired=[]
for metric in metrics:
    diffs=[episodes[(s,"AEFC-Full")][metric]-episodes[(s,"Supervisor-only")][metric] for s in range(80,90)]
    lo,hi,n=bootstrap_ci(diffs,20261207+len(paired))
    paired.append({"comparison":"AEFC-Full minus Supervisor-only","metric":metric,
                   "n_pairs":n,"mean_paired_difference":mean(diffs),
                   "bootstrap_ci95_low":lo,"bootstrap_ci95_high":hi,"bootstrap_replicates":BOOT})
common=[s for s in range(80,90) if episodes[(s,"AEFC-Full")]["exposed"] and episodes[(s,"Supervisor-only")]["exposed"]]
if common:
    diffs=[float(episodes[(s,"AEFC-Full")]["recovery_time_restricted_s"])-
           float(episodes[(s,"Supervisor-only")]["recovery_time_restricted_s"]) for s in common]
    lo,hi,n=bootstrap_ci(diffs,20261207+len(paired))
    paired.append({"comparison":"AEFC-Full minus Supervisor-only","metric":"restricted_mean_recovery_time_s_common_exposure",
                   "n_pairs":n,"mean_paired_difference":mean(diffs),"bootstrap_ci95_low":lo,
                   "bootstrap_ci95_high":hi,"bootstrap_replicates":BOOT})
with (OUT/"paired_effects.csv").open("w",newline="",encoding="utf-8") as f:
    w=csv.DictWriter(f,fieldnames=list(paired[0]));w.writeheader();w.writerows(paired)
audit={"status":"PASS_FULL_TRACE_AUDIT","episodes":20,"samples_per_episode":481,"total_samples":20*481,
       "seeds":"80..89","methods":list(METHODS),"physical_fault_impedance_varies_by_seed":True,
       "paired_fault_impedance_identical_across_methods":True,"controller_exploratory_mode":True,
       "full_network_safety_certified":False,"paired_common_exposure_seeds":common,
       "bootstrap_replicates":BOOT,"run_role":"independent_confirmatory","fault_impedance_pairs":{str(s):fault_pairs[i] for i,s in enumerate(range(80,90))},
       "interpretation":"Empirical physical efficacy under exploratory mode only; not a full-network safety certification."}
(OUT/"audit.json").write_text(json.dumps(audit,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps(audit,indent=2,ensure_ascii=False))
