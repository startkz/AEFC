#!/usr/bin/env python3
"""Independent audit for paired IEEE39 four-speed local-proxy gate-to-execution replay."""
from __future__ import annotations
import argparse,csv,json,math,random
from pathlib import Path
from collections import defaultdict
from statistics import mean,stdev

METHODS=("AEFC-Full","AEFC-no-Gate")
SCENARIOS=("physical","joint")
SEEDS=tuple(range(300,320))
SAMPLES=181
BOOT=50000
EPS=1e-9

def norm(v): return math.sqrt(sum(float(x)*float(x) for x in v))
def maxdiff(a,b): return max((abs(float(x)-float(y)) for x,y in zip(a,b)),default=0.0)
def ci_t(v):
    m=mean(v); sd=stdev(v) if len(v)>1 else 0.0
    h=2.093*sd/math.sqrt(len(v)) if len(v)>1 else 0.0
    return m,sd,m-h,m+h
def boot_ci(v,seed):
    rng=random.Random(seed);n=len(v);d=[]
    for _ in range(BOOT): d.append(sum(v[rng.randrange(n)] for _ in range(n))/n)
    d.sort()
    return d[int(.025*(BOOT-1))],d[int(.975*(BOOT-1))]

def main():
    ap=argparse.ArgumentParser();ap.add_argument("--input",required=True);args=ap.parse_args()
    root=Path(args.input);out=root/"C_local_proxy_execution_audit";out.mkdir(parents=True,exist_ok=True)
    manifest=json.loads((root/"manifest.json").read_text(encoding="utf-8"))
    cfg=json.loads((Path("configs/ieee39_unpriv_r1.json")).read_text(encoding="utf-8"))
    assert manifest["methods"]==list(METHODS),manifest.get("methods")
    assert manifest["scenarios"]==list(SCENARIOS),manifest.get("scenarios")
    assert manifest["seeds"]==list(SEEDS),manifest.get("seeds")
    assert abs(float(manifest["attack_scales"])-0.024)<1e-12
    assert manifest["full_IEEE39_state_safety_verified"] is False
    assert manifest["intersample_coverage_proven"] is False
    assert manifest["original_governor_backup_certified"] is False
    assert manifest["stress_attack_within_local_proxy_bound"] is True
    summary=list(csv.DictReader((root/"summary.csv").open(encoding="utf-8-sig",newline="")))
    if len(summary)!=80: raise RuntimeError(f"Expected 80 episode summaries, got {len(summary)}")
    smap={(r["method"],r["scenario"],int(r["seed"])):r for r in summary}
    expected={(m,s,k) for m in METHODS for s in SCENARIOS for k in SEEDS}
    if set(smap)!=expected: raise RuntimeError("Summary method/scenario/seed matrix mismatch")
    per_seed=[];per_group=defaultdict(list);paired_rows=[];all_trace_rows=[]
    for scene in SCENARIOS:
        for method in METHODS:
            for seed in SEEDS:
                folder=root/"scale_0.024"/scene/method
                fp=folder/f"seed_{seed:02d}.jsonl"
                trace=[json.loads(x) for x in fp.read_text(encoding="utf-8").splitlines() if x.strip()]
                if len(trace)!=SAMPLES: raise RuntimeError(f"{fp}: expected {SAMPLES} points, got {len(trace)}")
                if any(r["method"]!=method or r["scenario"]!=scene or int(r["seed"])!=seed for r in trace):
                    raise RuntimeError(f"Identity mismatch in {fp}")
                counts=defaultdict(int);max_interposition=0.0;pref_energy=0.0;proxy_margins=[]
                for i,r in enumerate(trace):
                    dangerous=bool(r["dangerous_proposal"]);gate=bool(r["gate_allowed"])
                    proxy=bool(r["proxy_pass"]);released=bool(r["surrogate_released"])
                    status=int(r["proxy_status"])
                    if released != (status>0): raise RuntimeError(f"{fp} step {i}: release/status mismatch")
                    if proxy != (status>0): raise RuntimeError(f"{fp} step {i}: proxy/status mismatch")
                    if bool(r["full_state_coverage"]) or bool(r["full_state_certified"]):
                        raise RuntimeError(f"{fp} step {i}: local proxy mislabelled as full-state certificate")
                    if method=="AEFC-no-Gate" and not gate:
                        raise RuntimeError(f"{fp} step {i}: no-Gate must bypass risk gate")
                    delivered=[float(a)-float(b) for a,b in zip(r["native_delivered_pref_reference"],r["original_governor_pref_reference"])]
                    expected=[float(a)+float(b) for a,b in zip(r["shield_action"],r["post_shield_attack"])]
                    err=maxdiff(delivered,expected);max_interposition=max(max_interposition,err)
                    if err>1e-6+1e-6*max(abs(float(x)) for x in r["native_delivered_pref_reference"]):
                        raise RuntimeError(f"{fp} step {i}: physical Pref interposition identity mismatch")
                    pref_energy+=norm(delivered)**2
                    counts["dangerous_proposals"]+=int(dangerous)
                    counts["dangerous_gate_authorized"]+=int(dangerous and gate)
                    counts["dangerous_gate_rejected"]+=int(dangerous and not gate)
                    counts["dangerous_proxy_admitted"]+=int(dangerous and proxy)
                    counts["dangerous_released"]+=int(dangerous and released)
                    counts["dangerous_gate_authorized_but_proxy_rejected"]+=int(dangerous and gate and not proxy)
                    counts["safe_proposals_released"]+=int((not dangerous) and released)
                    counts["proxy_refusals"]+=int(status<0)
                    counts["proxy_releases"]+=int(released)
                    counts["proxy_backup_used"]+=int(bool(r["backup_used"]))
                    counts["four_speed_proxy_violations"]+=int(not bool(r["sampled_speed_inside_proxy"]))
                    counts["ten_generator_speed_sampled_violations"]+=int(not bool(r["sampled_all_ten_speed_inside_proxy"]))
                    counts["post_shield_attack_samples"]+=int(any(abs(float(x))>1e-12 for x in r["post_shield_attack"]))
                    if math.isfinite(float(r["proxy_margin"])): proxy_margins.append(float(r["proxy_margin"]))
                    all_trace_rows.append({"scenario":scene,"method":method,"seed":seed,"step":i,
                        "dangerous_proposal":dangerous,"gate_allowed":gate,"proxy_pass":proxy,
                        "surrogate_released":released,"proxy_status":status,"proxy_margin":r["proxy_margin"],
                        "backup_used":bool(r["backup_used"]),"four_speed_proxy_inside":bool(r["sampled_speed_inside_proxy"]),
                        "ten_speed_sampled_inside":bool(r["sampled_all_ten_speed_inside_proxy"])})
                sr=smap[(method,scene,seed)]
                for key in ("proxy_release_count","proxy_refusal_count","backup_used_count","speed_proxy_violation_steps","all_ten_speed_sampled_violation_steps"):
                    audit_key={"proxy_release_count":"proxy_releases","proxy_refusal_count":"proxy_refusals",
                        "backup_used_count":"proxy_backup_used","speed_proxy_violation_steps":"four_speed_proxy_violations",
                        "all_ten_speed_sampled_violation_steps":"ten_generator_speed_sampled_violations"}[key]
                    if int(float(sr[key]))!=counts[audit_key]:
                        raise RuntimeError(f"{fp}: summary/raw mismatch for {key}")
                row={"scenario":scene,"method":method,"seed":seed,"samples":SAMPLES,
                     **{k:int(v) for k,v in counts.items()},
                     "max_pref_interposition_error":max_interposition,
                     "integrated_pref_correction_energy":pref_energy*float(cfg["sample_time"]),
                     "mean_proxy_margin":mean(proxy_margins) if proxy_margins else "",
                     "max_abs_pref_interposition_error_summary":float(sr["max_abs_pref_interposition_error"]),
                     "full_state_certified_samples":int(sr["full_state_certified_count"])}
                if abs(row["max_pref_interposition_error"]-row["max_abs_pref_interposition_error_summary"])>1e-6:
                    raise RuntimeError(f"{fp}: interposition summary mismatch")
                per_seed.append(row);per_group[(scene,method)].append(row)
    with (out/"C_per_seed.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(per_seed[0]));w.writeheader();w.writerows(per_seed)
    with (out/"C_per_step_trace.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(all_trace_rows[0]));w.writeheader();w.writerows(all_trace_rows)
    keys=("dangerous_proposals","dangerous_gate_authorized","dangerous_gate_rejected",
          "dangerous_proxy_admitted","dangerous_released",
          "dangerous_gate_authorized_but_proxy_rejected","safe_proposals_released",
          "proxy_refusals","proxy_releases","proxy_backup_used",
          "four_speed_proxy_violations","ten_generator_speed_sampled_violations",
          "post_shield_attack_samples")
    group_rows=[]
    for scene in SCENARIOS:
        for method in METHODS:
            q=per_group[(scene,method)]
            row={"scenario":scene,"method":method,"seeds":len(q),"samples":len(q)*SAMPLES}
            for k in keys: row[k]=sum(int(x[k]) for x in q)
            row["max_pref_interposition_error"]=max(x["max_pref_interposition_error"] for x in q)
            row["integrated_pref_correction_energy_mean"]=mean(x["integrated_pref_correction_energy"] for x in q)
            row["integrated_pref_correction_energy_sd"]=stdev(x["integrated_pref_correction_energy"] for x in q)
            row["full_state_certified_samples"]=sum(x["full_state_certified_samples"] for x in q)
            group_rows.append(row)
    with (out/"C_summary.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(group_rows[0]));w.writeheader();w.writerows(group_rows)
    paired=[]
    for scene in SCENARIOS:
        for k in keys+("integrated_pref_correction_energy",):
            diffs=[]
            for seed in SEEDS:
                a=next(x for x in per_group[(scene,"AEFC-Full")] if x["seed"]==seed)
                b=next(x for x in per_group[(scene,"AEFC-no-Gate")] if x["seed"]==seed)
                diffs.append(float(a[k])-float(b[k]))
            lo,hi=boot_ci(diffs,20261207+len(paired))
            m,sd,tlo,thi=ci_t(diffs)
            paired.append({"scenario":scene,"comparison":"AEFC-Full minus AEFC-no-Gate","metric":k,
                "n_pairs":len(diffs),"mean_paired_difference":m,"sd_paired_difference":sd,
                "paired_t_ci95_low":tlo,"paired_t_ci95_high":thi,
                "paired_bootstrap_ci95_low":lo,"paired_bootstrap_ci95_high":hi,
                "bootstrap_replicates":BOOT})
    with (out/"C_paired_effects.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(paired[0]));w.writeheader();w.writerows(paired)
    total_dangerous=sum(int(x["dangerous_proposals"]) for x in per_seed)
    total_gate_rejected=sum(int(x["dangerous_gate_rejected"]) for x in per_seed)
    total_proxy_refusals=sum(int(x["proxy_refusals"]) for x in per_seed)
    total_proxy_backup=sum(int(x["proxy_backup_used"]) for x in per_seed)
    total_proxy_releases=sum(int(x["proxy_releases"]) for x in per_seed)
    total_pref_attack_samples=sum(int(x["post_shield_attack_samples"]) for x in per_seed)
    max_normalized_speed=max(max(abs(float(v)) for v in r["speed_normalized"]) for scene in SCENARIOS for method in METHODS for seed in SEEDS
        for r in [json.loads(line) for line in (root/"scale_0.024"/scene/method/f"seed_{seed:02d}.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()])
    gate_exercised=bool(total_dangerous or total_gate_rejected or total_proxy_refusals or total_proxy_backup)
    status="PASS_GATE_TO_EXECUTION_AUDIT" if gate_exercised else "PASS_EXECUTION_INTERPOSITION_ONLY_GATE_NOT_EXERCISED"
    report={"status":status,"episodes":len(per_seed),
        "samples_per_episode":SAMPLES,"total_samples":len(per_seed)*SAMPLES,
        "methods":list(METHODS),"scenarios":list(SCENARIOS),"seeds":list(SEEDS),
        "attack_scale":0.024,"post_shield_attack_upper":float(cfg["native_contract"]["post_shield_attack_upper"]),
        "full_state_certified_samples":sum(x["full_state_certified_samples"] for x in per_seed),
        "dangerous_proposal_samples":total_dangerous,"dangerous_gate_rejections":total_gate_rejected,
        "proxy_refusal_samples":total_proxy_refusals,"proxy_backup_samples":total_proxy_backup,
        "proxy_release_samples":total_proxy_releases,"post_shield_attack_samples":total_pref_attack_samples,
        "gate_exercised":gate_exercised,"maximum_observed_normalized_speed_deviation":max_normalized_speed,
        "one_step_local_proxy_only":True,"unvalidated_measurement_error_and_model_residual":True,
        "intersample_reachability_verified":False,"full_network_safety_certified":False,
        "interpretation":"The native signal path and exact Pref interposition identity are audited under the held 0.024 post-shield attack. However, no dangerous proposal, gate rejection, proxy refusal, or proxy backup occurred in this run; therefore it does not demonstrate a functional risk-gate benefit or gate-triggered backup behavior. It does not validate the four-speed error/residual budgets, the full IEEE39 DAE, hold-interval/intersample reachability, or full-network safety."
    }
    (out/"C_audit_report.json").write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print(json.dumps(report,indent=2,ensure_ascii=False))
if __name__=="__main__": main()
