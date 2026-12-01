#!/usr/bin/env python3
import json
from pathlib import Path

p=Path("results/ieee39_full_grid_sensor_insertion_v1/full_grid_sensor_insertion_audit_v1.json")
d=json.loads(p.read_text(encoding="utf-8"))
assert d["planned_sensor_counts"]["total_sensor_blocks"]==133
assert d["inserted_sensor_counts"]["bus_voltage"]==41
assert d["inserted_sensor_counts"]["line_terminal_current"]==66
assert d["inserted_sensor_counts"]["transformer_winding_current"]==24
assert d["inserted_sensor_counts"]["total"]==131
assert d["pending_special_composite_sensor_count"]==2
assert d["all_safe_to_insert_sensor_blocks_inserted"] is True
assert d["all_sensor_outputs_captured"] is True
assert d["original_controller_wiring_modified"] is False
assert d["plant_trajectory_unchanged"] is True, d
assert d["branch_current_trajectory_unchanged"] is True, d
assert d["max_branch_current_trajectory_relative_difference"] <= 1e-5, d
assert d["current_sensor_phase_mapping_resolved_count"]==90
assert d["current_sensor_positive_polarity_count"] + d["current_sensor_negative_polarity_count"] == 90
assert d["bus_voltage_sensor_envelope_match_count"]==41, d
assert d["direct_current_sensor_target_count"]==90, d
assert d["direct_current_sensor_match_count"]==90, d
assert abs(d["direct_current_sensor_match_rate"]-1.0)<1e-12, d
assert d["composite_current_endpoint_count"]==1
assert d["composite_current_endpoint_match_count"]==1
assert d["composite_current_endpoint_reconciliation_pending"]==2
assert d["pending_special_composite_sensor_count"]==2
assert d["full_grid_measurement_instrumentation_complete"] is False
assert d["all_133_sensor_blocks_inserted"] is False
assert d["full_network_safety_certified"] is False
assert d["sensor_calibration_verified"] is False
assert d["sensor_error_bounds_verified"] is False
print(json.dumps({
 "status":d["status"],
 "planned_sensor_counts":d["planned_sensor_counts"],
 "inserted_sensor_counts":d["inserted_sensor_counts"],
 "pending_special_composite_sensor_count":d["pending_special_composite_sensor_count"],
 "bus_voltage_sensor_envelope_match_count":d["bus_voltage_sensor_envelope_match_count"],
 "current_sensor_match_count":d["direct_current_sensor_match_count"],
 "current_sensor_phase_mapping_resolved_count":d["current_sensor_phase_mapping_resolved_count"],
 "current_sensor_phase_identity_mapping_count":d["current_sensor_phase_identity_mapping_count"],
 "current_sensor_positive_polarity_count":d["current_sensor_positive_polarity_count"],
 "current_sensor_negative_polarity_count":d["current_sensor_negative_polarity_count"],
 "max_branch_current_trajectory_relative_difference":d["max_branch_current_trajectory_relative_difference"],
 "composite_current_endpoint_match_count":d["composite_current_endpoint_match_count"],
 "max_bus_voltage_trajectory_difference_pu":d["max_bus_voltage_trajectory_difference_pu"],
 "max_generator_speed_trajectory_difference_pu":d["max_generator_speed_trajectory_difference_pu"],
 "full_grid_measurement_instrumentation_complete":d["full_grid_measurement_instrumentation_complete"],
 "full_network_safety_certified":d["full_network_safety_certified"]
},indent=2))
