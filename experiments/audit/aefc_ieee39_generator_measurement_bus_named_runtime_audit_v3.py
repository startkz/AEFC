#!/usr/bin/env python3
import json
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
 "interpretation":"The 30 generator channels are mapped to their physical Simscape measurement source blocks and to unique columns in the original top-level generator bus. The converter output setting is recorded separately from the physical measurement-source unit. A converter Unit=1 parameter alone does not certify the underlying source unit or semantic scaling; source units remain pending unless independently exposed by the source block or a matching Simscape logging series. These channels cover generator-local speed, terminal voltage and rotor angle only. They are not all wired into the controller; only four speed channels are current online controller inputs. This is not a full IEEE39 state observer or safety certificate."
}
dst.parent.mkdir(parents=True,exist_ok=True)
dst.write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({k:v for k,v in report.items() if k!="channel_map"},indent=2,ensure_ascii=False))
