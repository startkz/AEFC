#!/usr/bin/env python3
import json
from pathlib import Path

p=Path("results/ieee39_safety_mapping/native_local_observability_probe_v10.json")
d=json.loads(p.read_text(encoding="utf-8"))
assert d["status"]=="DIAGNOSTIC_ATTEMPTS_COMPLETED", d
assert d["input_definition"].startswith("AEFC_NATIVE_CONTROLLER input port 1"), d["input_definition"]
assert d["linearization_controller_measurement_inputs"]==4
attempts=d.get("attempts",[])
assert len(attempts)==2, len(attempts)
for a in attempts:
    assert a["status"]=="LOCAL_LINEARIZED_DIAGNOSTIC_ONLY", a
    assert a["state_dimension"]>0 and a["input_dimension"]==4 and a["output_dimension"]==44, a
    groups={x["name"]:x for x in a["channel_groups"]}
    assert set(groups)=={"current_4_online_speed","all_10_generator_speed","all_30_generator_outputs"}
    assert groups["current_4_online_speed"]["output_count"]==4
    assert groups["all_10_generator_speed"]["output_count"]==10
    assert groups["all_30_generator_outputs"]["output_count"]==30
report={
 "status":"PASS_LOCAL_LINEARIZED_4_VS_10_VS_30_OUTPUT_DIAGNOSTIC",
 "model":d["model"],"attempts":attempts,
 "output_map":d["output_map"],
 "full_network_observer_verified":False,
 "index_one_DAE_validated":False,
 "bounded_nonlinear_model_residual_verified":False,
 "guaranteed_intersample_tube":False,
 "interpretation":"This compares local closed-loop plant/controller observability when the four native speed measurements are injected at the controller measurement input, using the existing 4 online speed channels, 10 generator speed outputs, and all 30 native generator measurement outputs. It is not an open-loop plant-only observability result. Rank is reported under several numerical thresholds and after column normalization because raw observability matrices are ill-conditioned. The state-space realization includes Simulink/Simscape realization states and varies with operating point. No global nonlinear DAE observability, bounded-error state estimate, full network coverage, or safety certificate is inferred."
}
out=Path("results/ieee39_safety_mapping/local_observability_audit_v10.json")
out.write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({"status":report["status"],"attempt_summaries":[{"time_s":a["time_s"],"state_dimension":a["state_dimension"],"groups":a["channel_groups"]} for a in attempts]},indent=2))
