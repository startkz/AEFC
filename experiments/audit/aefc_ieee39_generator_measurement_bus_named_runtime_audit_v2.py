#!/usr/bin/env python3
import json
import pathlib

source = pathlib.Path("results/ieee39_safety_mapping/native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json")
output = pathlib.Path("results/ieee39_safety_mapping/generator_measurement_bus_named_runtime_audit_v2.json")
data = json.loads(source.read_text(encoding="utf-8"))
records = data["per_generator_channel_captures"]
assert len(records) == 10, len(records)
assert data["full_generator_bus_dimension"] == 30, data["full_generator_bus_dimension"]
assert data["runtime_samples"] >= 2, data["runtime_samples"]
assert all(row["channel_count"] == 3 and len(row["elements"]) == 3 for row in records)
assert data["original_bus_creator_signal_labels_modified"] is False
assert data["original_measurement_bus_fields_modified"] is False
assert data["controller_wiring_modified"] is False
assert data["source_role_order_verified"] is True, data
assert data["flattened_vector_order_verified"] is True, data

roles = ["rotor_speed", "terminal_voltage", "rotor_electrical_angle"]
channel_map = data["channel_map"]
assert len(channel_map) == 30, len(channel_map)
for g in range(10):
    group = channel_map[g * 3:(g + 1) * 3]
    assert [x["role"] for x in group] == roles, (g, group)
    assert all(x["generator"] == records[g]["generator"] for x in group)
    assert all(x["source_block_path"] for x in group), (g, group)

names_present = all(bool(x["source_signal_label"]) for x in channel_map)
units_present = all(bool(x["unit"]) for x in channel_map)
source_paths_present = all(bool(x["source_block_path"]) for x in channel_map)
report = {
    "status": "PASS_NONINVASIVE_RUNTIME_CHANNEL_ORDER_AND_SOURCE_MAP",
    "generator_count": 10,
    "channels_per_generator": 3,
    "runtime_dimension": 30,
    "runtime_samples": data["runtime_samples"],
    "runtime_sample_period_s": data["runtime_sample_period_s"],
    "source_role_order_verified": data["source_role_order_verified"],
    "flattened_vector_order_verified": data["flattened_vector_order_verified"],
    "flattened_vector_order_max_abs_error": data["flattened_vector_order_max_abs_error"],
    "flattened_vector_order_max_relative_error": data["flattened_vector_order_max_relative_error"],
    "channel_map": channel_map,
    "source_signal_labels_present": names_present,
    "unit_metadata_complete": units_present,
    "source_paths_present": source_paths_present,
    "measurements_sink_fields": data["measurements_sink_fields"],
    "measurements_sink_selects_rotor_angle": False,
    "generator_bus_routed_to_AEFCNativeController": False,
    "controller_physical_measurement_channels": 4,
    "original_bus_creator_signal_labels_modified": False,
    "original_measurement_bus_fields_modified": False,
    "controller_wiring_modified": False,
    "sensor_integrity_verified": False,
    "sensor_error_bounds_verified": False,
    "full_network_safety_certified": False,
    "interpretation": (
        "This run verifies the runtime order and source provenance of the existing 30-channel generator bus "
        "without changing original Bus Creator labels, bus elements, plant wiring, or controller wiring. "
        "Source signal labels and units are reported as observed; missing metadata remains unresolved. "
        "The probe does not establish sensor authentication, calibration/error bounds, full-state observability, "
        "or full-network safety."
    ),
}
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps({k: v for k, v in report.items() if k != "channel_map"}, indent=2))
