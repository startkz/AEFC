#!/usr/bin/env python3
import csv,json,math
from pathlib import Path
root=Path("results/ieee39_sqrt_input_trace_v1")
report=json.loads((root/"sqrt_input_trace_report.json").read_text(encoding="utf-8"))
rows=list(csv.DictReader((root/"sqrt_input_signal_summary.csv").open(encoding="utf-8-sig",newline="")))
cand=list(csv.DictReader((root/"sqrt_input_candidate_samples.csv").open(encoding="utf-8-sig",newline="")))
if len(rows)!=10: raise RuntimeError(f"Expected ten logged AVR Sqrt input signals, got {len(rows)}")
if len({r["block"] for r in rows})!=10: raise RuntimeError("Duplicate or missing Sqrt block identities")
if len(cand)<80: raise RuntimeError(f"Expected at least 80 candidate rows, got {len(cand)}")
if any(int(r["sample_count"])<2 or int(r["signal_width"])<1 for r in rows):
    raise RuntimeError("A Sqrt input signal has insufficient samples or invalid width")
if report["sqrt_block_count"]!=10 or report["logged_signal_count"]!=10:
    raise RuntimeError("MATLAB report block/logging count mismatch")
candidate_status=report["candidate_status"]
if len(candidate_status)!=8: raise RuntimeError("Expected eight operating-point candidates")
valid=[x for x in candidate_status if x["all_ten_regular"]]
selected=valid[0]["time_s"] if valid else None
if selected is not None and abs(selected-float(report["selected_common_regular_time_s"]))>1e-9:
    raise RuntimeError("Selected common regular operating point mismatch")
audit={
 "status":"PASS_NATIVE_SQRT_SIGNAL_TRACE_AUDIT",
 "sqrt_blocks":10,"logged_signals":10,
 "candidate_times":len(candidate_status),
 "common_regular_candidate_count":len(valid),
 "selected_common_regular_time_s":selected,
 "negative_real_samples_total":sum(int(r["negative_real_samples"]) for r in rows),
 "zero_real_samples_total":sum(int(r["zero_real_samples"]) for r in rows),
 "nonzero_complex_samples_total":sum(int(r["nonzero_complex_samples"]) for r in rows),
 "all_ten_positive_or_complex_regular_at_selected_time":selected is not None,
 "native_solver_configuration_preserved":bool(report["native_solver_configuration_preserved"]),
 "plant_parameters_changed":bool(report["plant_parameters_changed"]),
 "interpretation":report["interpretation"]
}
(root/"sqrt_input_trace_audit.json").write_text(json.dumps(audit,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps(audit,indent=2,ensure_ascii=False))
