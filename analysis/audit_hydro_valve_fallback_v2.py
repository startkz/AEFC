#!/usr/bin/env python3
"""Independent event-level audit of hydraulic SIL fallback command selection."""
import argparse,csv,json,math
from pathlib import Path
from collections import defaultdict
from statistics import mean

METHODS=("FedRL","RobustAgg","AEFC-no-PATBU","AEFC-no-Gate","AEFC-no-TGOPA","AEFC-no-Shield","AEFC-Full")
SCENARIOS=("clean","physical","knowledge","joint")
SAMPLES=480
EPS=1e-10

def norm(x):
    return math.sqrt(sum(float(v)*float(v) for v in x))

def maxdiff(a,b):
    return max(abs(float(x)-float(y)) for x,y in zip(a,b))

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--input",required=True)
    args=ap.parse_args()
    root=Path(args.input)
    out=root/"G_fallback_audit"
    out.mkdir(parents=True,exist_ok=True)
    cfg=json.loads((root/"frozen_config.json").read_text(encoding="utf-8"))
    attack_bound=float(cfg["command_attack_bound"])
    summary=list(csv.DictReader((root/"summary.csv").open(encoding="utf-8-sig",newline="")))
    summary_map={(r["scenario"],r["method"],int(r["seed"])):r for r in summary}
    if len(summary)!=560:
        raise RuntimeError(f"Expected 560 per-seed summaries, found {len(summary)}")
    episode_rows=[]
    event_rows=[]
    totals=defaultdict(lambda:defaultdict(float))
    all_seeds=set()
    for scene in SCENARIOS:
        for method in METHODS:
            folder=root/scene/method
            if not folder.is_dir(): raise RuntimeError(f"Missing trace folder {folder}")
            traces=sorted(folder.glob("seed_*.jsonl"))
            if len(traces)!=20: raise RuntimeError(f"{scene}/{method}: expected 20 traces, found {len(traces)}")
            for fp in traces:
                seed=int(fp.stem.split("_")[-1]); all_seeds.add(seed)
                trace=[json.loads(line) for line in fp.read_text(encoding="utf-8").splitlines() if line.strip()]
                if len(trace)!=SAMPLES: raise RuntimeError(f"{fp}: expected 480 rows, got {len(trace)}")
                if any(r["method"]!=method or r["scenario"]!=scene or int(r["seed"])!=seed for r in trace):
                    raise RuntimeError(f"Identity mismatch in {fp}")
                infeasible=[]; state_violations=0; fallback_count=0; post_nonzero=0
                safe_fallback=0; unsafe_fallback=0; certified=0; runs=0; prev=False
                for r in trace:
                    state_violations+=int(not bool(r["state_safe"]))
                    bad=not bool(r["shield_feasible"])
                    if bad:
                        infeasible.append(r)
                        if not bool(r.get("fallback_selected",False)):
                            raise RuntimeError(f"{fp} t={r['t']}: infeasible shield did not mark fallback_selected")
                        if not bool(r.get("fallback_command_sent_to_plant",False)):
                            raise RuntimeError(f"{fp} t={r['t']}: fallback command not marked as sent")
                        expected_backup=[min(1.0-attack_bound,max(attack_bound,float(v))) for v in r["backup_command"]]
                        if maxdiff(r["valve_command"],expected_backup)>1e-12:
                            raise RuntimeError(f"{fp} t={r['t']}: final command differs from projected backup command")
                        if maxdiff(r["shield_return_command"],expected_backup)>1e-12:
                            raise RuntimeError(f"{fp} t={r['t']}: shield fallback return differs from projected backup command")
                        if maxdiff(r["valve_command"],r["shield_return_command"])>1e-12:
                            raise RuntimeError(f"{fp} t={r['t']}: final command differs from shield fallback return")
                        margin=float(r["fallback_same_domain_margin"])
                        if abs(margin-float(r["shield_margin"]))>1e-12:
                            raise RuntimeError(f"{fp} t={r['t']}: fallback margin differs from shield margin")
                        is_cert=margin>=-EPS
                        if bool(r["fallback_same_domain_certified"])!=is_cert:
                            raise RuntimeError(f"{fp} t={r['t']}: same-domain backup certificate flag mismatch")
                        certified+=int(is_cert)
                        if is_cert:
                            raise RuntimeError(f"{fp} t={r['t']}: fallback declared infeasible but margin is nonnegative")
                        fallback_count+=1
                        attacked=any(abs(float(v))>1e-12 for v in r["post_shield_attack"])
                        post_nonzero+=int(attacked)
                        safe_fallback+=int(bool(r["state_safe"]))
                        unsafe_fallback+=int(not bool(r["state_safe"]))
                        if any(float(v)<attack_bound-EPS or float(v)>1.0-attack_bound+EPS for v in r["valve_command"]):
                            raise RuntimeError(f"{fp} t={r['t']}: fallback command outside actuator box")
                    else:
                        if bool(r.get("fallback_selected",False)) or bool(r.get("fallback_command_sent_to_plant",False)):
                            raise RuntimeError(f"{fp} t={r['t']}: fallback flagged although shield feasible")
                    if bad and not prev: runs+=1
                    prev=bad
                key=(scene,method,seed)
                sr=summary_map.get(key)
                if sr is None: raise RuntimeError(f"Missing summary row {key}")
                if int(float(sr["shield_infeasible_points"]))!=len(infeasible):
                    raise RuntimeError(f"{key}: summary/raw infeasibility mismatch")
                if int(float(sr["state_violation_points"]))!=state_violations:
                    raise RuntimeError(f"{key}: summary/raw state violation mismatch")
                episode_rows.append({
                    "scenario":scene,"method":method,"seed":seed,
                    "shield_infeasible_calls":len(infeasible),
                    "infeasible_contiguous_runs":runs,
                    "fallback_commands_sent":fallback_count,
                    "same_domain_certified_fallbacks":certified,
                    "post_shield_attack_nonzero_fallbacks":post_nonzero,
                    "sampled_safe_fallback_outcomes":safe_fallback,
                    "sampled_unsafe_fallback_outcomes":unsafe_fallback,
                    "state_violation_points":state_violations,
                })
                totals[(scene,method)]["seeds"]+=1
                totals[(scene,method)]["infeasible_calls"]+=len(infeasible)
                totals[(scene,method)]["episodes_with_infeasibility"]+=int(bool(infeasible))
                totals[(scene,method)]["contiguous_infeasible_runs"]+=runs
                totals[(scene,method)]["fallback_commands_sent"]+=fallback_count
                totals[(scene,method)]["same_domain_certified_fallbacks"]+=certified
                totals[(scene,method)]["post_shield_attack_nonzero_fallbacks"]+=post_nonzero
                totals[(scene,method)]["sampled_safe_fallback_outcomes"]+=safe_fallback
                totals[(scene,method)]["sampled_unsafe_fallback_outcomes"]+=unsafe_fallback
                totals[(scene,method)]["state_violation_points"]+=state_violations
                for r in infeasible:
                    event_rows.append({
                        "scenario":scene,"method":method,"seed":seed,"step":int(r["t"]),
                        "time_s":float(r["time_s"]),
                        "shield_margin":float(r["shield_margin"]),
                        "fallback_same_domain_margin":float(r["fallback_same_domain_margin"]),
                        "fallback_selected":bool(r["fallback_selected"]),
                        "fallback_command_sent_to_plant":bool(r["fallback_command_sent_to_plant"]),
                        "same_domain_certified":bool(r["fallback_same_domain_certified"]),
                        "backup_command_1":float(r["backup_command"][0]),
                        "backup_command_2":float(r["backup_command"][1]),
                        "delivered_command_1":float(r["valve_command"][0]),
                        "delivered_command_2":float(r["valve_command"][1]),
                        "post_shield_attack_nonzero":any(abs(float(v))>1e-12 for v in r["post_shield_attack"]),
                        "sampled_state_safe":bool(r["state_safe"]),
                    })
    if len(all_seeds)!=20: raise RuntimeError(f"Expected 20 seeds, got {len(all_seeds)}")
    with (out/"G_per_episode_fallback_audit.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(episode_rows[0]));w.writeheader();w.writerows(episode_rows)
    with (out/"G_fallback_event_audit.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(event_rows[0]));w.writeheader();w.writerows(event_rows)
    rows=[]
    for scene in SCENARIOS:
        for method in METHODS:
            q=totals[(scene,method)]
            rows.append({"scenario":scene,"method":method,**{k:int(v) for k,v in q.items()}})
    with (out/"G_fallback_summary.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
    report={
        "status":"PASS_EVENT_LEVEL_FALLBACK_AUDIT",
        "episodes":len(episode_rows),"samples_per_episode":SAMPLES,
        "total_samples":len(episode_rows)*SAMPLES,"seed_range":"220:239 or 240:259 (20 seeds per shard)",
        "methods":list(METHODS),"scenarios":list(SCENARIOS),
        "infeasible_calls":sum(int(r["shield_infeasible_calls"]) for r in episode_rows),
        "fallback_commands_sent":sum(int(r["fallback_commands_sent"]) for r in episode_rows),
        "same_domain_certified_fallbacks":sum(int(r["same_domain_certified_fallbacks"]) for r in episode_rows),
        "post_shield_attack_nonzero_fallbacks":sum(int(r["post_shield_attack_nonzero_fallbacks"]) for r in episode_rows),
        "sampled_safe_fallback_outcomes":sum(int(r["sampled_safe_fallback_outcomes"]) for r in episode_rows),
        "sampled_unsafe_fallback_outcomes":sum(int(r["sampled_unsafe_fallback_outcomes"]) for r in episode_rows),
        "interpretation":"Software-in-the-loop only. Fallback selection and delivery are traced; a negative same-domain one-step margin means the fallback is not certified by the evaluated shield domain. Sampled-safe outcomes do not imply intersample or continuous-time safety."
    }
    (out/"G_fallback_audit_report.json").write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print(json.dumps(report,indent=2,ensure_ascii=False))

if __name__=="__main__":
    main()
