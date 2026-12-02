#!/usr/bin/env python3
"""Strictly audit the native IEEE39 state-coordinate and sensor-output map."""
import json
import sys
from pathlib import Path

R=Path("results")
probe_path=R/"ieee39_state_mapping_v1/sensorized_full_output_state_mapping_v1.json"
sensor_path=R/"ieee39_full_grid_sensor_insertion_v1/full_grid_sensor_insertion_audit_v1.json"
series_path=R/"ieee39_safety_mapping/native_simscape_full_series_registry_v3.json"
native_path=R/"ieee39_fullstate_p0/original_native_state_inventory.json"
out_path=R/"ieee39_state_mapping_v1/state_mapping_audit_v1.json"

probe=json.loads(probe_path.read_text(encoding="utf-8"))
sensor=json.loads(sensor_path.read_text(encoding="utf-8"))
series=json.loads(series_path.read_text(encoding="utf-8"))
native=json.loads(native_path.read_text(encoding="utf-8"))

state_map=probe.get("state_coordinate_map",[])
n=int(probe.get("state_dimension",0) or 0)
output_map=probe.get("linearization_output_map",[])
series_rows=series.get("series_registry",[])
series_paths={x.get("path","") for x in series_rows}
sensor_status=sensor.get("status")

# Reclassify the original xout records by their native Simscape block paths.
# The 20 EVAL_KEY/INPUT_* records are solver inputs, not dynamic state coordinates.
native_entries=native.get("state_entries",[])
native_counts={"simscape_local_solver_state_vector":0,"simscape_solver_input":0,
               "simulink_discrete_state":0,"other_logged":0}
native_entries_by_role={k:0 for k in native_counts}
for row in native_entries:
    bp=row.get("blockpath","")
    if "/EVAL_KEY/STATE_" in bp:
        role="simscape_local_solver_state_vector"
    elif "/EVAL_KEY/INPUT_" in bp:
        role="simscape_solver_input"
    elif row.get("name")=="DSTATE":
        role="simulink_discrete_state"
    else:
        role="other_logged"
    native_counts[role]+=int(row.get("n_signal_components",0) or 0)
    native_entries_by_role[role]+=1
native_local_solver_state_vector_components=native_counts["simscape_local_solver_state_vector"]
native_solver_input_components=native_counts["simscape_solver_input"]
native_total_logged_components=sum(native_counts.values())
linearization_ok=probe.get("linearization_success") is True
matrices_finite=all(probe.get(k) is True for k in
                    ("A_is_finite","B_is_finite","C_is_finite","D_is_finite"))
output_map_structural_complete=(
    len(output_map)==133 and
    probe.get("output_scalar_name_count")==409 and
    probe.get("measurement_scalar_output_count")==399 and
    probe.get("generator_speed_scalar_output_start")==400 and
    probe.get("generator_speed_scalar_output_end")==409 and
    len(probe.get("generator_speed_output_names",[]))==10 and
    probe.get("output_point_count")==134
)
linearization_io_dimensions_complete=(
    linearization_ok and probe.get("output_dimension")==409 and
    probe.get("input_dimension")==4 and
    probe.get("output_dimension_matches_sensor_map") is True
)
state_map_complete=(
    linearization_ok and n>0 and len(state_map)==n and
    probe.get("state_coordinate_block_map_complete") is True and
    probe.get("state_coordinate_component_identity_map_complete") is True and
    probe.get("state_dimension_matches_operating_point_state_count") is True and
    all(x.get("coordinate_component_identity_mapped") is True for x in state_map)
)
missing_paths=[]
sensor_output_scalar_coverage=[]
referenced_paths=set()
for row in output_map:
    paths=row.get("reference_simscape_series_paths") or []
    if not paths:
        missing_paths.append({"sensor_id":row.get("sensor_id"),"reason":"no_simscape_series_path"})
    for p in paths:
        referenced_paths.add(p)
        if p not in series_paths:
            missing_paths.append({"sensor_id":row.get("sensor_id"),"missing_path":p})
    lo=int(row.get("output_scalar_start",0) or 0)
    hi=int(row.get("output_scalar_end",0) or 0)
    sensor_output_scalar_coverage.extend(range(lo,hi+1))
measurement_paths_complete=(
    output_map_structural_complete and not missing_paths and
    sorted(sensor_output_scalar_coverage)==list(range(1,400))
)
current_rows=[x for x in output_map if x.get("sensor_type") in
              ("branch_terminal_current","composite_current")]
voltage_rows=[x for x in output_map if x.get("sensor_type")=="bus_voltage"]
current_phase_polarity_complete=(
    len(current_rows)==92 and
    all(x.get("phase_permutation")=="123" and x.get("polarity_sign")==-1
        for x in current_rows)
)
voltage_phase_polarity_claims_absent=(
    len(voltage_rows)==41 and
    all(x.get("phase_permutation")=="not_independently_verified" and
        x.get("polarity_sign")==0 for x in voltage_rows)
)
series_complete=(
    bool(series.get("simscape_log_available")) and
    not bool(series.get("truncated")) and
    not bool(series.get("series_registry_truncated")) and
    int(series.get("series_leaves_encountered",0))==
    int(series.get("series_leaves_included",0))
)
sensor_preflight_pass=(
    sensor_status=="PASS_133_SENSOR_INSERTION_AND_COMPOSITE_KCL_PREFLIGHT" and
    sensor.get("inserted_sensor_counts",{}).get("total")==133 and
    sensor.get("bus_voltage_sensor_envelope_match_count")==41 and
    sensor.get("direct_current_sensor_match_count")==90 and
    sensor.get("composite_current_endpoint_match_count")==2 and
    sensor.get("composite_current_endpoint_kcl_verified_count")==2 and
    sensor.get("current_sensor_phase_identity_mapping_count")==92 and
    sensor.get("current_sensor_negative_polarity_count")==92 and
    sensor.get("all_sensor_outputs_captured") is True and
    sensor.get("full_grid_measurement_instrumentation_complete") is True and
    sensor.get("branch_current_trajectory_unchanged") is True
)
state_snapshot_value_match=probe.get("native_state_snapshot_equivalence_verified") is True
stage2_mapping_complete=(
    linearization_ok and linearization_io_dimensions_complete and matrices_finite and
    sensor_preflight_pass and series_complete and state_map_complete and
    measurement_paths_complete and current_phase_polarity_complete and
    voltage_phase_polarity_claims_absent
)
stage2_full_native_alignment_complete=stage2_mapping_complete and state_snapshot_value_match
if stage2_full_native_alignment_complete:
    status="PASS_NATIVE_STATE_COORDINATE_AND_133_SENSOR_OUTPUT_PROVENANCE_MAP"
elif not linearization_ok:
    status="BLOCKED_SENSORIZED_LINEARIZATION_NOT_OBTAINED"
elif not measurement_paths_complete:
    status="PARTIAL_SENSOR_OUTPUT_TO_SIMSCAPE_VARIABLE_MAP"
elif not state_map_complete:
    status="PARTIAL_NATIVE_STATE_COORDINATE_MAP"
elif not linearization_io_dimensions_complete:
    status="PARTIAL_LINEARIZATION_IO_DIMENSIONS"
elif not state_snapshot_value_match:
    status="PASS_STRUCTURAL_MAP_SOLVER_MODE_EQUIVALENCE_PENDING"
else:
    status="PARTIAL_EVIDENCE_OR_SENSOR_RECONCILIATION"

report={
    "status":status,
    "stage2_state_mapping_complete":stage2_mapping_complete,
    "stage2_full_native_alignment_complete":stage2_full_native_alignment_complete,
    "linearization_success":linearization_ok,
    "linearization_state_dimension":n,
    "linearization_input_dimension":probe.get("input_dimension"),
    "linearization_output_dimension":probe.get("output_dimension"),
    "linearization_matrices_finite":matrices_finite,
    "linearization_io_dimensions_complete":linearization_io_dimensions_complete,
    "sensor_output_map_structurally_complete":output_map_structural_complete,
    "state_coordinate_count":len(state_map),
    "operating_point_state_record_count":probe.get("operating_point_state_count"),
    "operating_point_state_scalar_component_count":probe.get("operating_point_state_scalar_component_count"),
    "state_coordinates_mapped_to_native_block_and_component":int(
        probe.get("coordinates_with_component_identity_map",0) or 0),
    "state_coordinate_identity_map_complete":state_map_complete,
    "state_dimension_matches_operating_point_state_count":probe.get(
        "state_dimension_matches_operating_point_state_count"),
    "input_dimension_matches_four_channel_shield":probe.get(
        "input_dimension_matches_four_channel_shield"),
    "state_coordinates_with_sensorized_xout_value_match":int(
        probe.get("coordinates_with_component_value_match",0) or 0),
    "state_coordinates_with_original_native_xout_value_match":int(
        probe.get("coordinates_with_original_native_component_value_match",0) or 0),
    "native_state_snapshot_equivalence_verified":state_snapshot_value_match,
    "max_original_native_component_relative_error":probe.get(
        "max_original_native_component_relative_error"),
    "original_native_xout_entry_count":native.get("n_state_entries",0),
    "original_native_operating_point_state_count":probe.get("operating_point_state_scalar_component_count"),
    "original_native_operating_point_state_record_count":probe.get("operating_point_state_count"),
    "original_native_simscape_local_solver_state_vector_scalar_components":native_local_solver_state_vector_components,
    "original_native_simulink_discrete_state_scalar_components":native_counts["simulink_discrete_state"],
    "original_native_simscape_solver_input_scalar_components":native_solver_input_components,
    "original_native_total_logged_scalar_components":native_total_logged_components,
    "original_native_state_entries_by_role":native_entries_by_role,
    "sensorized_output_points":len(output_map),
    "sensorized_measurement_scalar_outputs":399,
    "generator_speed_scalar_outputs":10,
    "generator_speed_output_names":probe.get("generator_speed_output_names",[]),
    "total_linearized_scalar_outputs":409,
    "measurement_output_to_simscape_path_map_complete":measurement_paths_complete,
    "measurement_reference_simscape_path_count":len(referenced_paths),
    "missing_or_unresolved_simscape_paths":missing_paths,
    "bus_voltage_sensor_count":len(voltage_rows),
    "branch_terminal_current_sensor_count":len(current_rows),
    "current_phase_identity_and_polarity_verified":current_phase_polarity_complete,
    "voltage_phase_identity_or_polarity_claimed":not voltage_phase_polarity_claims_absent,
    "sensor_insertion_preflight_pass":sensor_preflight_pass,
    "simscape_series_registry_complete":series_complete,
    "simscape_series_leaves":int(series.get("series_leaves_included",0)),
    "direct_state_to_algebraic_variable_identity":False,
    "dae_equation_level_coupling_map_verified":False,
    "full_physical_state_alignment_verified":False,
    "full_state_observability_verified":False,
    "sensor_calibration_verified":False,
    "independent_sensor_error_coverage_verified":False,
    "nonlinear_reachable_tube_verified":False,
    "intersample_safety_verified":False,
    "branch_thermal_limits_validated":False,
    "backup_governor_viability_verified":False,
    "full_network_safety_certified":False,
    "interpretation":(
        "Each retained linearized state coordinate is mapped to a native Simulink "
        "block/state component using StatePath and the operating-point StateName/Block "
        "metadata. Original xout path/value matches are supplementary and are not "
        "required for semantic state identity because Simscape Local Solver logs "
        "packed STATE_* vectors and INPUT_* records. Those packed records are reported "
        "separately and are not interpreted as independent physical dynamic states. "
        "The 133 sensor outputs map 399 scalar measurement channels to physical "
        "Simscape series paths; ten generator-speed outputs are additional measurements. "
        "Current sensor phase order and polarity use measured reconciliation results. "
        "Voltage sensor phase order/polarity are deliberately left unclaimed. This "
        "provenance map is not a complete equation-level DAE decomposition, online "
        "observability proof, sensor calibration, nonlinear reachable tube or safety "
        "certificate."
    )
}
out_path.parent.mkdir(parents=True,exist_ok=True)
out_path.write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({k:v for k,v in report.items() if k!="missing_or_unresolved_simscape_paths"},
                 indent=2,ensure_ascii=False))
if not stage2_mapping_complete:
    sys.exit(1)
