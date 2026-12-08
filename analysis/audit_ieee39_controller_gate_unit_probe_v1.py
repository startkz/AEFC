#!/usr/bin/env python3
import csv,json
from pathlib import Path
root=Path("results/ieee39_controller_gate_unit_probe_v1")
report=json.loads((root/"controller_gate_unit_probe.json").read_text(encoding="utf-8"))
rows=list(csv.DictReader((root/"controller_gate_unit_probe.csv").open(encoding="utf-8-sig",newline="")))
if len(rows)!=5: raise RuntimeError(f"Expected 5 controller/mode cases, got {len(rows)}")
by={(r["case_name"],int(r["method"])):r for r in rows}
for key in [("clean_in_domain",7),("clean_in_domain",4),("stale_forged_observation",7),("stale_forged_observation",4),("outside_local_proxy_domain",7)]:
    if key not in by: raise RuntimeError(f"Missing unit case {key}")
for mc in (7,4):
    r=by[("clean_in_domain",mc)]
    if r["gate_allowed"].lower()!="true" or r["released"].lower()!="true" or r["proxy_pass"].lower()!="true":
        raise RuntimeError(f"Clean in-domain case did not pass: method={mc}, row={r}")
full=by[("stale_forged_observation",7)]
nogate=by[("stale_forged_observation",4)]
if full["gate_allowed"].lower()!="false" or full["dangerous"].lower()!="true":
    raise RuntimeError(f"AEFC-Full did not reject the synthetic dangerous stale/forged proposal: {full}")
if nogate["gate_allowed"].lower()!="true":
    raise RuntimeError(f"AEFC-no-Gate did not bypass the risk gate: {nogate}")
if full["released"].lower()=="true" and full["backup_used"].lower()!="true":
    raise RuntimeError(f"Gate-selected backup was released but not logged as used: {full}")
outside=by[("outside_local_proxy_domain",7)]
if float(outside["proxy_status"])!=-13 or outside["released"].lower()!="false" or outside["proxy_pass"].lower()!="false":
    raise RuntimeError(f"Out-of-domain state did not fail closed with -13: {outside}")
if any(r["full_state_certified"].lower()=="true" for r in rows):
    raise RuntimeError("Four-speed unit probe must never claim full-state certification")
audit={
 "status":"PASS_SYNTHETIC_CONTROLLER_GATE_UNIT_AUDIT",
 "cases":len(rows),
 "clean_gate_and_proxy_cases":2,
 "stale_forged_full_gate_rejected":True,
 "no_gate_ablation_bypassed_risk_gate":True,
 "out_of_domain_proxy_fail_closed_status":-13,
 "full_state_certified":False,
 "native_ieee39_plant_in_loop":False,
 "interpretation":"This validates the software-level branch behavior only. The stale/forged observation is deliberately synthetic and outside the declared sensor-error envelope; no physical efficacy or safety claim follows."
}
(root/"controller_gate_unit_audit.json").write_text(json.dumps(audit,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps(audit,indent=2,ensure_ascii=False))
