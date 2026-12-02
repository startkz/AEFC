#!/usr/bin/env python3
"""Audit the IEEE39 differential-state and algebraic-variable provenance map.

This audit deliberately distinguishes:
  (1) linearized coordinates mapped to native Simulink block states,
  (2) logged Simscape physical-variable paths,
  (3) a complete DAE/online-state/safety certificate (not claimed here).
"""
import json
import sys
from pathlib import Path

ROOT=Path("results")
probe_path=ROOT/"ieee39_state_mapping_v1/state_mapping_probe_v1.json"
native_path=ROOT/"ieee39_fullstate_p0/original_native_state_inventory.json"
series_path=ROOT/"ieee39_safety_mapping/native_simscape_full_series_registry_v3.json"
out_dir=ROOT/"ieee39_state_mapping_v1"
out_dir.mkdir(parents=True,exist_ok=True)

probe=json.loads(probe_path.read_text(encoding="utf-8"))
native=json.loads(native_path.read_text(encoding="utf-8"))
series=json.loads(series_path.read_text(encoding="utf-8"))

entries=probe.get("state_coordinate_map",[])
n=int(probe.get("linearization_state_dimension",0) or 0)
op_mapped=sum(bool(x.get("operating_point_block")) for x in entries)
native_mapped=sum(int(x.get("native_xout_match_count",0) or 0)>0 for x in entries)
analysis_mapped=sum(int(x.get("analysis_xout_match_count",0) or 0)>0 for x in entries)
unmapped=[x for x in entries if not x.get("operating_point_block") or
          int(x.get("native_xout_match_count",0) or 0)==0]

registry=series.get("series_registry",[])
wanted={
    "bus_voltage":41,
    "line_phase_current":102,
    "transformer_winding_current":24,
    "rotor_angle_candidate":20,
    "generator_terminal_voltage_candidate":20,
}
physical={}
for category,expected in wanted.items():
    rows=[x for x in registry if x.get("category")==category]
    physical[category]={
        "count":len(rows),
        "expected_from_native_topology":expected,
        "count_matches_expected":len(rows)==expected,
        "variables":[{
            "path":x.get("path",""),
            "native_relative_path":"/".join(str(x.get("path","")).split("/")[1:]),
            "parent_path":x.get("parent_path",""),
            "leaf_name":x.get("leaf_name",""),
            "unit":x.get("unit",""),
            "value_shape":x.get("value_shape",[]),
            "samples":x.get("samples",0)
        } for x in rows]
    }

series_complete=(
    bool(series.get("simscape_log_available")) and
    not bool(series.get("truncated")) and
    not bool(series.get("series_registry_truncated")) and
    int(series.get("series_leaves_encountered",0))==
    int(series.get("series_leaves_included",0)) and
    all(v["count_matches_expected"] for v in physical.values())
)
matrices_finite=all(probe.get(k) is True for k in
                    ("A_is_finite","B_is_finite","C_is_finite","D_is_finite"))
linearization_success=probe.get("linearization_success") is True
coordinate_map_complete=(
    linearization_success and n>0 and len(entries)==n and
    op_mapped==n and native_mapped==n and analysis_mapped==n and
    matrices_finite
)
solver_mode_equivalent=(
    probe.get("native_linearization_valid_for_original_solver_mode") is True and
    probe.get("original_vs_analysis_state_trajectory_equivalence_verified") is True
)
stage2_mapping_complete=coordinate_map_complete and series_complete and solver_mode_equivalent

if stage2_mapping_complete:
    status="PASS_NATIVE_STATE_AND_PHYSICAL_VARIABLE_PROVENANCE_MAP"
elif not linearization_success:
    status="BLOCKED_LINEARIZATION_NOT_OBTAINED"
elif not coordinate_map_complete:
    status="PARTIAL_LINEARIZATION_COORDINATE_MAPPING"
elif not series_complete:
    status="PARTIAL_SIMSCAPE_PHYSICAL_VARIABLE_REGISTRY"
else:
    status="STRUCTURAL_MAP_ONLY_SOLVER_MODE_EQUIVALENCE_UNVERIFIED"

report={
    "status":status,
    "linearization_success":linearization_success,
    "linearization_state_dimension":n,
    "linearization_matrices_finite":matrices_finite,
    "linearization_coordinates_total":len(entries),
    "coordinates_mapped_to_operating_point_block":op_mapped,
    "coordinates_mapped_to_analysis_xout":analysis_mapped,
    "coordinates_mapped_to_original_native_xout":native_mapped,
    "unmapped_coordinate_count":len(unmapped),
    "unmapped_coordinates":unmapped,
    "original_native_xout_entry_count":int(native.get("n_state_entries",0)),
    "original_native_xout_scalar_component_estimate":int(
        native.get("n_scalar_dynamic_components_estimate",0)),
    "analysis_xout_entry_count":int(probe.get("analysis_xout_entry_count",0)),
    "analysis_xout_scalar_component_estimate":int(
        probe.get("analysis_xout_scalar_components",0)),
    "original_native_model_local_solver_enabled":probe.get(
        "original_solver_has_local_solver"),
    "analysis_copy_all_local_solvers_off":probe.get(
        "all_analysis_local_solvers_off"),
    "original_load_initial_state_off":probe.get(
        "original_load_initial_state_off"),
    "original_vs_analysis_common_state_count":probe.get(
        "original_vs_analysis_common_state_count",0),
    "original_vs_analysis_max_relative_state_error":probe.get(
        "original_vs_analysis_max_relative_state_error"),
    "solver_mode_equivalence_verified":solver_mode_equivalent,
    "differential_state_coordinate_map_complete":coordinate_map_complete,
    "simscape_physical_variable_registry_complete":series_complete,
    "physical_variable_counts":{
        k:{kk:vv for kk,vv in v.items() if kk!="variables"}
        for k,v in physical.items()
    },
    "physical_variable_paths":physical,
    "direct_state_coordinate_to_algebraic_variable_identity":False,
    "dae_equation_level_state_algebraic_link_verified":False,
    "full_physical_state_alignment_verified":False,
    "full_state_observability_verified":False,
    "online_sensor_integrity_verified":False,
    "nonlinear_reachable_tube_verified":False,
    "intersample_safety_verified":False,
    "full_network_safety_certified":False,
    "interpretation":(
        "Differential state coordinates must map through operating-point block "
        "metadata and native xout paths. Simscape logged bus voltages, line currents, "
        "transformer winding currents, rotor-angle candidates and terminal-voltage "
        "candidates form a separate physical-variable registry; they are not extra "
        "independent state dimensions. A complete DAE equation-level coupling map, "
        "online observer, sensor integrity proof, reachable tube and safety certificate "
        "are not established by this audit."
    )
}
(out_dir/"state_mapping_audit_v1.json").write_text(
    json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
print(json.dumps({k:v for k,v in report.items() if k not in
                  ("unmapped_coordinates","physical_variable_paths")},indent=2,
                 ensure_ascii=False))
if not stage2_mapping_complete:
    sys.exit(1)
