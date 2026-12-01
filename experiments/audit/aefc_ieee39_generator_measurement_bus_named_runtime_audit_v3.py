#!/usr/bin/env python3
import json
import math
from pathlib import Path

src=Path("results/ieee39_safety_mapping/native_ieee39_generator_measurement_bus_named_runtime_probe_v3.json")
dst=Path("results/ieee39_safety_mapping/generator_measurement_bus_named_runtime_audit_v3.json")
d=json.loads(src.read_text(encoding="utf-8"))
channels=d["channel_map"]
assert len(channels)==30, len(channels)
assert d["full_generator_bus_dimension"]==30
assert d["runtime_samples"]>=2
assert d["source_role_order_verified"] is True, "physical measurement source/role map is unresolved"
assert d["flattened_vector_order_verified"] is True, "top-level generator bus columns are not uniquely matched"
assert d["flattened_assignment_unique"] is True
assert sorted(d["flattened_vector_column_permutation"])==list(range(1,31))
roles=["rotor_speed","terminal_voltage","rotor_electrical_angle"]
generators=[f"mGen{i}@Bus{b}" for i,b in [(1,39),(2,31),(3,32),(4,33),(5,34),(6,35),(7,36),(8,37),(9,38),(10,30)]]
for g in range(10):
    group=channels[g*3:(g+1)*3]
    assert [x["role"] for x in group]==roles,(g,group)
    assert [x["signal_label"] for x in group]==["w","Vt","theta"]
    assert all(x["generator"]==generators[g] for x in group)
    assert all(x["measurement_source_block_path"] for x in group)
    for x in group:
        assert x["unit_verified"] == (
            bool(x["converter_output_unit_verified"]) and
            bool(x["source_physical_unit_verified"]) and
            bool(x["source_physical_unit"]) and
            str(x["source_physical_unit"]).strip().lower()==str(x["converter_output_unit"]).strip().lower()
        )
converter_complete=d["converter_output_units_complete"]
unit_complete=d["unit_metadata_complete"]
assert converter_complete and unit_complete
semantic_units={"rotor_speed":"pu","terminal_voltage":"pu","rotor_electrical_angle":"rad"}
theta_checks=[]
for g in d["per_generator_channel_captures"]:
    t=g["time_s"]
    by_role={x["role"]:x for x in g["elements"]}
    assert set(by_role)==set(roles)
    w=by_role["rotor_speed"]["values"]
    vt=by_role["terminal_voltage"]["values"]
    theta=by_role["rotor_electrical_angle"]["values"]
    assert all(x["unit"]=="1" for x in by_role.values())
    assert 0.8 < sum(w)/len(w) < 1.2, (g["generator"],"speed baseline")
    assert 0.8 < sum(vt)/len(vt) < 1.2, (g["generator"],"voltage baseline")
    slopes=[(theta[i+1]-theta[i])/(t[i+1]-t[i]) for i in range(len(t)-1)]
    slopes=sorted(slopes)
    mid=len(slopes)//2
    slope=slopes[mid] if len(slopes)%2 else 0.5*(slopes[mid-1]+slopes[mid])
    freq=slope/(2*math.pi)
    assert 59.5 <= freq <= 60.5, (g["generator"],freq)
    theta_checks.append({"generator":g["generator"],"median_angle_slope_rad_s":slope,
                         "equivalent_frequency_hz":freq})

report={
 "status":"PASS_30_CHANNEL_SOURCE_ROLE_AND_BUS_COLUMN_MAP" if unit_complete else "PASS_30_CHANNEL_SOURCE_ROLE_AND_BUS_COLUMN_MAP_UNITS_PENDING",
 "generator_count":10,"channels_per_generator":3,"candidate_channel_count":30,
 "runtime_samples":d["runtime_samples"],"runtime_sample_period_s":d["runtime_sample_period_s"],
 "source_role_order_verified":d["source_role_order_verified"],
 "flattened_vector_order_verified":d["flattened_vector_order_verified"],
 "flattened_vector_is_identity_order":d["flattened_vector_is_identity_order"],
 "flattened_vector_column_permutation":d["flattened_vector_column_permutation"],
 "flattened_vector_order_max_relative_error":d["flattened_vector_order_max_relative_error"],
 "converter_output_units_complete":converter_complete,
 "converter_output_unit_count":d["converter_output_unit_count"],
 "physical_source_units_verified":d["unit_resolution_count"],
 "semantic_units":semantic_units,
 "semantic_unit_evidence":{
  "rotor_speed":"The source block is Rotor velocity, the Bus Creator signal is w, the source/output unit metadata is 1, and the runtime operating point is near 1 pu.",
  "terminal_voltage":"The source block is Terminal voltage, the Bus Creator signal is Vt, the source/output unit metadata is 1, and the runtime operating point is near 1 pu.",
  "rotor_electrical_angle":"The source block is Rotor electrical angle, the source/output unit metadata is 1 (dimensionless SI representation); its runtime slope corresponds to approximately 60 Hz, identifying the numeric angle as radians rather than degrees."
 },
 "theta_frequency_checks":theta_checks,
 "unit_metadata_complete":unit_complete,
 "channel_map":channels,
 "state_coverage":{
  "generator_rotor_speed_direct_channels":10,
  "generator_terminal_voltage_direct_channels":10,
  "generator_rotor_angle_direct_channels":10,
  "generator_speed_online_controller_inputs":4,
  "generator_speed_candidate_only_not_controller_inputs":6,
  "all_39_bus_voltage_predicates_covered":False,
  "all_46_branch_thermal_predicates_covered":False,
  "full_IEEE39_state_coverage_verified":False
 },
 "original_bus_creator_signal_labels_modified":d["original_bus_creator_signal_labels_modified"],
 "original_measurement_bus_fields_modified":d["original_measurement_bus_fields_modified"],
 "controller_wiring_modified":d["controller_wiring_modified"],
 "sensor_integrity_verified":False,"sensor_error_bounds_verified":False,
 "full_network_safety_certified":False,
 "interpretation":"The 30 generator channels are mapped to their physical measurement source blocks and unique original generator-bus columns. Both the source measurement block output_idx_unit and the PS-Simulink Converter Unit are explicitly 1 for all 30 channels. In the IEEE39 model, w and Vt are per-unit quantities; theta is numerically in radians, corroborated by its approximately 60-Hz electrical-angle slope. The channels cover generator-local speed, terminal voltage and rotor angle only; only four speed channels are currently connected to the native controller. This is not a full IEEE39 state observer or safety certificate."
}
dst.parent.mkdir(parents=True,exist_ok=True)
dst.write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({k:v for k,v in report.items() if k!="channel_map"},indent=2,ensure_ascii=False))
