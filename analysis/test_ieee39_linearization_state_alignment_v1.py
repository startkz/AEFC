#!/usr/bin/env python3
"""Regression checks for the evidence report; no fixed state dimensions are assumed."""
import json
from pathlib import Path

p=Path("results/ieee39_state_mapping_v1/state_mapping_audit_v1.json")
d=json.loads(p.read_text(encoding="utf-8"))
assert "status" in d
assert "linearization_state_dimension" in d
assert "state_coordinate_identity_map_complete" in d
assert "measurement_output_to_simscape_path_map_complete" in d
assert "original_native_simscape_local_solver_state_vector_scalar_components" in d
assert "original_native_operating_point_state_count" in d
assert d["full_physical_state_alignment_verified"] is False
assert d["full_state_observability_verified"] is False
assert d["full_network_safety_certified"] is False
if d["stage2_state_mapping_complete"]:
    assert d["linearization_success"] is True
    assert d["linearization_matrices_finite"] is True
    assert d["linearization_output_dimension"]==409
    assert d["linearization_input_dimension"]==4
    assert d["sensorized_output_points"]==133
    assert d["state_coordinate_identity_map_complete"] is True
    assert d["measurement_output_to_simscape_path_map_complete"] is True
    assert d["state_coordinate_count"]==d["original_native_operating_point_state_count"]
print(json.dumps({
    "status":d["status"],
    "stage2_state_mapping_complete":d["stage2_state_mapping_complete"],
    "linearization_state_dimension":d["linearization_state_dimension"],
    "linearization_input_dimension":d["linearization_input_dimension"],
    "original_native_operating_point_state_count":d["original_native_operating_point_state_count"],
    "original_native_simscape_local_solver_state_vector_scalar_components":d["original_native_simscape_local_solver_state_vector_scalar_components"],
    "sensorized_output_points":d["sensorized_output_points"],
    "state_coordinate_identity_map_complete":d["state_coordinate_identity_map_complete"],
    "measurement_output_to_simscape_path_map_complete":d["measurement_output_to_simscape_path_map_complete"],
    "full_network_safety_certified":d["full_network_safety_certified"]
},indent=2,ensure_ascii=False))
