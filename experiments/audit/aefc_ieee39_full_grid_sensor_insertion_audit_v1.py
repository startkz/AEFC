#!/usr/bin/env python3
import json
from pathlib import Path

p=Path("results/ieee39_full_grid_sensor_insertion_v1/full_grid_sensor_insertion_audit_v1.json")
d=json.loads(p.read_text(encoding="utf-8"))

assert d["status"]=="PASS_133_SENSOR_INSERTION_AND_COMPOSITE_KCL_PREFLIGHT", d
assert d["planned_sensor_counts"]["total_sensor_blocks"]==133
assert d["inserted_sensor_counts"]["bus_voltage"]==41
assert d["inserted_sensor_counts"]["line_terminal_current"]==68
assert d["inserted_sensor_counts"]["transformer_winding_current"]==24
assert d["inserted_sensor_counts"]["total"]==133
assert d["pending_special_composite_sensor_count"]==0
assert d["all_133_sensor_blocks_inserted"] is True
assert d["all_safe_to_insert_sensor_blocks_inserted"] is True
assert d["all_sensor_outputs_captured"] is True
assert d["original_controller_wiring_modified"] is False
assert d["plant_trajectory_unchanged"] is True, d
assert d["max_bus_voltage_trajectory_difference_pu"]<=1e-5
assert d["max_generator_speed_trajectory_difference_pu"]<=1e-5
assert d["branch_current_trajectory_unchanged"] is True
assert d["branch_current_trajectory_target_count"]==123
assert d["branch_current_trajectory_match_count"]==123
assert d["max_branch_current_trajectory_relative_difference"]<=1e-5

assert d["direct_current_sensor_target_count"]==90
assert d["direct_current_sensor_match_count"]==90
assert abs(d["direct_current_sensor_match_rate"]-1.0)<1e-12
assert d["composite_current_endpoint_count"]==2
assert d["composite_current_endpoint_match_count"]==2
assert d["composite_current_endpoint_reconciliation_pending"]==0
assert d["composite_current_endpoint_kcl_verified_count"]==2
assert d["composite_current_endpoint_kcl_max_normalized_error"]<=1e-3
assert d["current_sensor_target_count"]==92
assert d["current_sensor_match_count"]==92
assert d["current_sensor_phase_mapping_resolved_count"]==92
assert d["current_sensor_phase_identity_mapping_count"]==92
assert d["current_sensor_positive_polarity_count"]==0
assert d["current_sensor_negative_polarity_count"]==92

composite={x["component"]:x for x in d["composite_endpoint_kcl_records"]}
assert set(composite)=={"B19 to B16","B25 to B26"}
for name,row in composite.items():
    assert row["matched"] is True, (name,row)
    assert row["kcl_verified"] is True, (name,row)
    assert row["phase_permutation"]=="123", (name,row)
    assert row["polarity_sign"]==-1, (name,row)
    assert row["kcl_normalized_max_abs_error"]<=1e-3, (name,row)
    assert row["match_basis"]=="composite_node_kcl_sum_of_busbar_port_currents"

assert d["full_grid_measurement_instrumentation_complete"] is True
assert d["sensor_calibration_verified"] is False
assert d["sensor_error_bounds_verified"] is False
assert d["sensor_integrity_verified"] is False
assert d["full_state_observer_verified"] is False
assert d["full_network_safety_certified"] is False

print(json.dumps({
    "status":d["status"],
    "inserted_sensor_counts":d["inserted_sensor_counts"],
    "direct_current_sensor_matches":d["direct_current_sensor_match_count"],
    "composite_current_endpoint_kcl_verified":d["composite_current_endpoint_kcl_verified_count"],
    "composite_kcl_max_normalized_error":d["composite_current_endpoint_kcl_max_normalized_error"],
    "phase_identity_channels":d["current_sensor_phase_identity_mapping_count"],
    "negative_polarity_channels":d["current_sensor_negative_polarity_count"],
    "bus_port_current_trajectory_matches":d["branch_current_trajectory_match_count"],
    "max_bus_port_current_trajectory_relative_difference":d["max_branch_current_trajectory_relative_difference"],
    "plant_trajectory_unchanged":d["plant_trajectory_unchanged"],
    "full_grid_measurement_instrumentation_complete":d["full_grid_measurement_instrumentation_complete"],
    "full_network_safety_certified":d["full_network_safety_certified"]
},indent=2))
