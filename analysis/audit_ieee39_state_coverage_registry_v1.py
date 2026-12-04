#!/usr/bin/env python3
import json
from pathlib import Path
p=Path("results/ieee39_safety_mapping/ieee39_state_coverage_registry_v1.json")
d=json.loads(p.read_text(encoding="utf-8"))
assert d["status"]=="PASS_SIMULATION_INSTRUMENTATION_COVERAGE_REGISTRY_ONLY"
assert d["bus_port_current_topology"]["bus_port_current_series_count"]==123
assert d["bus_port_current_topology"]["bus_port_series_mapping_complete"] is True
assert d["bus_port_current_topology"]["branch_endpoint_metadata_match_count"]==46
assert d["bus_port_current_topology"]["line_component_count"]==34
assert d["bus_port_current_topology"]["transformer_component_count"]==12
assert d["bus_port_current_topology"]["branch_component_side_terminal_port_map_verified"] is False
assert d["bus_port_current_topology"]["signed_current_orientation_verified"] is False
assert d["generator_candidate_measurements"]["count"]==30
assert d["generator_candidate_measurements"]["source_role_order_verified"] is True
assert d["generator_candidate_measurements"]["generator_bus_column_order_verified"] is True
assert d["generator_candidate_measurements"]["controller_online_speed_inputs"]==4
assert d["generator_candidate_measurements"]["physical_source_unit_semantics_verified"] is True
assert d["generator_candidate_measurements"]["semantic_units"]=={"rotor_speed":"pu","terminal_voltage":"pu","rotor_electrical_angle":"rad"}
assert d["bus_voltage_measurements"]["planned_physical_sections"]==41
assert d["bus_voltage_measurements"]["unique_logical_bus_predicates"]==39
assert d["branch_current_measurements"]["line_component_count"]==34
assert d["branch_current_measurements"]["line_components_both_terminals_instrumented"]==34
assert d["branch_current_measurements"]["line_components_one_terminal_deferred"]==0
assert d["branch_current_measurements"]["transformer_component_count"]==12
assert d["branch_current_measurements"]["transformers_both_windings_instrumented"]==12
assert d["branch_current_measurements"]["inserted_current_sensor_phase_mapping_resolved_count"]==92
assert d["branch_current_measurements"]["inserted_current_sensor_positive_polarity_count"] + d["branch_current_measurements"]["inserted_current_sensor_negative_polarity_count"] == 92
assert d["branch_current_measurements"]["composite_current_endpoint_kcl_verified_count"]==2
assert d["branch_current_measurements"]["composite_current_endpoint_kcl_max_normalized_error"]<=1e-3
assert d["branch_current_measurements"]["branch_current_trajectory_target_count"]==123
assert d["branch_current_measurements"]["branch_current_trajectory_match_count"]==123
assert d["branch_current_measurements"]["branch_current_trajectory_unchanged"] is True
assert d["branch_current_measurements"]["max_branch_current_trajectory_relative_difference"] <= 1e-5
assert d["aggregate_coverage"]["candidate_scalar_measurements_if_all_safe_targets_inserted"]==429
assert d["aggregate_coverage"]["all_46_branch_current_path_instrumentation"] is True
assert d["aggregate_coverage"]["trusted_gateway_connected_scalar_channels"]==0
assert len(d["required_next_evidence"])==7
assert "67 named generator AVR/governor state paths" in d["required_next_evidence"][3]
assert d["aggregate_coverage"]["full_IEEE39_state_observability_verified"] is False
assert d["trust_and_certification"]["actuation_authorized"] is False
print(json.dumps({
 "status":d["status"],
 "generator_channels":d["generator_candidate_measurements"]["count"],
 "bus_sections":d["bus_voltage_measurements"]["planned_physical_sections"],
 "line_terminal_sensors_inserted":d["branch_current_measurements"]["inserted_line_terminal_sensors"],
 "transformer_winding_sensors_inserted":d["branch_current_measurements"]["inserted_transformer_winding_sensors"],
 "lines_both_ends":d["branch_current_measurements"]["line_components_both_terminals_instrumented"],
 "lines_one_end_deferred":d["branch_current_measurements"]["line_components_one_terminal_deferred"],
 "transformers_both_windings":d["branch_current_measurements"]["transformers_both_windings_instrumented"],
 "trusted_gateway_connected_scalar_channels":d["aggregate_coverage"]["trusted_gateway_connected_scalar_channels"],
 "full_state_observability_verified":d["aggregate_coverage"]["full_IEEE39_state_observability_verified"]
},indent=2))
