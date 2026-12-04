#!/usr/bin/env python3
"""Compare native xout inventory paths with the local IEEE39 linearization.

Only exact block-path/name overlap is counted. This does not equate xout entries
with state-space coordinates and does not certify a full physical DAE state.
"""
import argparse
import json
from pathlib import Path

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--linearization",required=True)
    ap.add_argument("--xout",required=True)
    ap.add_argument("--output",required=True)
    a=ap.parse_args()
    lin=json.loads(Path(a.linearization).read_text(encoding="utf-8"))
    xout=json.loads(Path(a.xout).read_text(encoding="utf-8"))
    entries=xout["state_entries"]
    xpaths={}
    for e in entries:
        p=e["blockpath"]
        prefix=xout["model"]+"/Generators/"
        if p.startswith(prefix):
            p=p[len(prefix):]
        xpaths[p]=e
    attempts=[]
    for q in lin["attempts"]:
        names=list(q.get("state_names",[]))
        named=[n for n in names if not n.startswith("STATE_")]
        generic=[n for n in names if n.startswith("STATE_")]
        matched=[]
        for n in named:
            if n in xpaths:
                e=xpaths[n]
                matched.append({
                    "linearization_state_name":n,
                    "xout_entry_name":e["name"],
                    "xout_blockpath":e["blockpath"],
                    "xout_state_class":e["state_class"],
                    "xout_signal_components":e["n_signal_components"]
                })
        unmatched_named=[n for n in named if n not in xpaths]
        attempts.append({
            "time_s":q["time_s"],
            "state_dimension":q["state_dimension"],
            "input_dimension":q["input_dimension"],
            "output_dimension":q["output_dimension"],
            "named_path_state_count":len(named),
            "generic_STATE_1_coordinate_count":len(generic),
            "exact_block_path_name_match_count":len(matched),
            "unmatched_named_path_state_count":len(unmatched_named),
            "matched_states":matched,
            "unmatched_named_path_states":unmatched_named
        })
    report={
        "status":"PASS_PARTIAL_STATE_PATH_CORRESPONDENCE_ONLY",
        "linearization_model":lin["model"],
        "xout_model":xout["model"],
        "xout_inventory_entries":xout["n_state_entries"],
        "xout_estimated_scalar_components":xout["n_scalar_dynamic_components_estimate"],
        "xout_entries_by_source":xout.get("entries_by_source",{}),
        "linearization_attempts":attempts,
        "state_coordinate_alignment_verified":False,
        "full_physical_state_alignment_verified":False,
        "full_state_observability_verified":False,
        "observer_prior_alignment_verified":False,
        "full_network_safety_certified":False,
        "interpretation":"The comparison finds exact block-path/name overlap for the explicitly named generator AVR/governor states. The remaining linearization coordinates are generic STATE_1(i) entries without a physical block-path identity in this inventory. The xout inventory is from the original native model while the linearization is from an unprivileged copy; matching names establish provenance correspondence only, not numerical state-coordinate equality. The 976 logged scalar components are not independent physical degrees of freedom. No complete DAE state map, observer prior, nonlinear error tube or safety certificate is established."
    }
    Path(a.output).parent.mkdir(parents=True,exist_ok=True)
    Path(a.output).write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print(json.dumps({
        "status":report["status"],
        "xout_entries":report["xout_inventory_entries"],
        "xout_scalar_components":report["xout_estimated_scalar_components"],
        "attempts":[{k:q[k] for k in ("time_s","state_dimension","named_path_state_count","generic_STATE_1_coordinate_count","exact_block_path_name_match_count","unmatched_named_path_state_count")} for q in attempts],
        "state_coordinate_alignment_verified":False
    },indent=2))
if __name__=="__main__":main()
