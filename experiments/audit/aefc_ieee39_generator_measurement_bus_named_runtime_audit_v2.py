#!/usr/bin/env python3
import json
import pathlib

source=pathlib.Path("results/ieee39_safety_mapping/native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json")
output=pathlib.Path("results/ieee39_safety_mapping/generator_measurement_bus_named_runtime_audit_v2.json")
data=json.loads(source.read_text(encoding="utf-8"))
assert data["status"]=="PASS_NATIVE_GENERATOR_SOURCE_CAPTURE_AND_FLATTENED_ORDER",data
assert data["full_generator_bus_dimension"]==30
assert data["runtime_samples"]>=2
assert data["flattened_vector_order_verified"] is True,data
assert len(data["channel_map"])==30
assert len(data["source_capture_provenance"])==30
assert data["original_bus_creator_signal_labels_modified"] is False
assert data["original_measurement_bus_fields_modified"] is False
assert data["controller_wiring_modified"] is False

roles=["rotor_speed","terminal_voltage","rotor_electrical_angle"]
channel_map=data["channel_map"]
for g in range(10):
    group=channel_map[g*3:(g+1)*3]
    assert [x["role"] for x in group]==roles,(g,group)
    assert len({x["generator"] for x in group})==1
    assert all(x["source_block_path"] for x in group),(g,group)
    assert [x["flattened_vector_index"] for x in group]==list(range(g*3+1,g*3+4))
units_present=all(bool(x["unit"]) for x in channel_map)
runtime_names_present=all(bool(x["runtime_name"]) for x in channel_map)
source_paths_present=all(bool(x["source_block_path"]) for x in channel_map)
report={
 "status":"PASS_NATIVE_GENERATOR_SOURCE_CAPTURE_AND_FLATTENED_ORDER",
 "generator_count":10,
 "channels_per_generator":3,
 "runtime_dimension":30,
 "runtime_samples":data["runtime_samples"],
 "runtime_sample_period_s":data["runtime_sample_period_s"],
 "flattened_vector_order_verified":data["flattened_vector_order_verified"],
 "flattened_vector_order_max_abs_error":data["flattened_vector_order_max_abs_error"],
 "flattened_vector_order_max_relative_error":data["flattened_vector_order_max_relative_error"],
 "channel_map":channel_map,
 "runtime_source_names_present":runtime_names_present,
 "runtime_unit_metadata_complete":units_present,
 "source_paths_present":source_paths_present,
 "source_units_captured":data["source_units_captured"],
 "runtime_bus_element_names_verified":False,
 "known_measurements_sink_fields":data["known_measurements_sink_fields"],
 "measurements_sink_selects_rotor_angle":False,
 "rotor_angle_bus_element_name":data["rotor_angle_bus_element_name"],
 "generator_bus_routed_to_AEFCNativeController":False,
 "controller_physical_measurement_channels":4,
 "original_bus_creator_signal_labels_modified":False,
 "original_measurement_bus_fields_modified":False,
 "controller_wiring_modified":False,
 "sensor_integrity_verified":False,
 "sensor_error_bounds_verified":False,
 "full_network_safety_certified":False,
 "interpretation":(
  "The 30 scalar sources feeding the per-generator Bus Creators are captured directly from their converter outputs. "
  "The captured source trajectories match the original top-level Generators vector channel by channel. This establishes "
  "source-to-flattened-vector order and records available unit metadata, but does not certify physical sensor calibration, "
  "sensor integrity, full-state observability, or full-network safety. The internal rotor-angle Bus Element label remains "
  "unresolved because the existing Measurements sink selects only w and Vt."
 )
}
output.parent.mkdir(parents=True,exist_ok=True)
output.write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({k:v for k,v in report.items() if k!="channel_map"},indent=2,ensure_ascii=False))
