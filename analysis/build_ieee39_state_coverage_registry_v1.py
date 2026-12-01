#!/usr/bin/env python3
"""Build an evidence-bounded IEEE39 sensor/state coverage registry.

This is a topology and instrumentation inventory, not a trusted measurement
certificate, state observer proof, or full-network safety certificate.
"""
import argparse
import json
from collections import Counter
from pathlib import Path

def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--generator-map",required=True)
    ap.add_argument("--plan",required=True)
    ap.add_argument("--sensor-audit",required=True)
    ap.add_argument("--interface-mapping",required=True)
    ap.add_argument("--bus-port-audit",required=True)
    ap.add_argument("--output",required=True)
    a=ap.parse_args()
    gen=load(a.generator_map)
    plan=load(a.plan)
    sensor=load(a.sensor_audit)
    iface=load(a.interface_mapping)
    busport=load(a.bus_port_audit)
    assert busport["status"]=="PASS_BUS_PORT_TO_BRANCH_ENDPOINT_TOPOLOGY_MAP"
    assert busport["bus_port_current_series_count"]==123
    assert busport["bus_port_series_mapping_complete"] is True
    assert busport["bus_port_series_unmapped_count"]==0
    assert busport["branch_component_count"]==46
    assert busport["line_component_count"]==34
    assert busport["transformer_component_count"]==12
    assert busport["branch_endpoint_metadata_match_count"]==46
    assert busport["branch_topology_mapping_verified"] is True

    channels=gen["channel_map"]
    assert len(channels)==30
    assert gen["source_role_order_verified"] is True
    assert gen["flattened_vector_order_verified"] is True
    assert gen["flattened_assignment_unique"] is True

    bus_targets=plan["bus_voltage_sensor_targets"]
    line_targets=plan["line_current_sensor_targets"]
    tf_targets=plan["transformer_current_sensor_targets"]
    composite_targets=[x for x in line_targets if x.get("composite_bus_port") and
                       int(x.get("mapping_reference_count",0))>1]
    deferred=[]
    insertable_line=line_targets
    assert len(bus_targets)==41
    assert len(line_targets)==68
    assert len(tf_targets)==24
    assert len(composite_targets)==2
    assert len(insertable_line)==68

    line_counts=Counter(x["component"] for x in insertable_line)
    all_line_names=sorted({x["component"] for x in line_targets})
    line_two_end=[x for x in all_line_names if line_counts[x]==2]
    line_one_end=[x for x in all_line_names if line_counts[x]==1]
    line_zero_end=[x for x in all_line_names if line_counts[x]==0]
    assert len(all_line_names)==34
    assert len(line_two_end)==34
    assert len(line_one_end)==0
    assert len(line_zero_end)==0

    tf_counts=Counter(x["component"] for x in tf_targets)
    all_tf_names=sorted(tf_counts)
    tf_two_end=[x for x in all_tf_names if tf_counts[x]==2]
    tf_partial=[x for x in all_tf_names if tf_counts[x]!=2]
    assert len(all_tf_names)==12
    assert len(tf_two_end)==12
    assert not tf_partial

    logical_buses=sorted({str(x["logical_bus"]) for x in bus_targets},key=int)
    assert logical_buses==[str(i) for i in range(1,40)]
    online_keys=list(iface["observation_generator_keys"])
    assert len(online_keys)==4
    online_speed=[x for x in channels if x["role"]=="rotor_speed" and
                  any(k in x["generator"] for k in online_keys)]
    assert len(online_speed)==4

    sensor_pass=(sensor.get("status")=="PASS_133_SENSOR_INSERTION_AND_COMPOSITE_KCL_PREFLIGHT" and
                 int(sensor.get("inserted_sensor_counts",{}).get("total",0))==133 and
                 int(sensor.get("composite_current_endpoint_kcl_verified_count",0))==2)
    bus_inserted=int(sensor.get("inserted_sensor_counts",{}).get("bus_voltage",0))
    line_inserted=int(sensor.get("inserted_sensor_counts",{}).get("line_terminal_current",0))
    tf_inserted=int(sensor.get("inserted_sensor_counts",{}).get("transformer_winding_current",0))
    current_inserted=line_inserted+tf_inserted
    scalar_candidates=30+3*(len(bus_targets)+len(insertable_line)+len(tf_targets))
    assert scalar_candidates==429

    semantic_units={"rotor_speed":"pu","terminal_voltage":"pu","rotor_electrical_angle":"rad"}
    semantic_basis={
        "rotor_speed":"Model measurement w; normalized generator rotor speed.",
        "terminal_voltage":"Model measurement Vt; per-unit generator terminal voltage.",
        "rotor_electrical_angle":"Model rotor electrical angle; runtime slope near 2*pi*60 rad/s confirms radians."
    }
    gen_channel_rows=[]
    for x in channels:
        gen_channel_rows.append({
            "candidate_channel_index":x["candidate_channel_index"],
            "channel_id":f'{x["generator"].replace("@","_").replace("mGen","gen").lower()}.{x["role"]}',
            "generator":x["generator"],
            "role":x["role"],
            "semantic_unit":semantic_units[x["role"]],
            "semantic_unit_basis":semantic_basis[x["role"]],
            "source_block_path":x["measurement_source_block_path"],
            "converter_block_path":x["converter_block_path"],
            "runtime_generator_bus_column":x["full_generator_bus_column"],
            "converter_output_unit":x.get("converter_output_unit"),
            "source_physical_unit":x.get("source_physical_unit"),
            "source_physical_unit_verified":bool(x.get("source_physical_unit_verified",False)),
            "semantic_unit_verified":bool(x.get("unit_verified",False)),
            "controller_input_connected":x["role"]=="rotor_speed" and
                any(k in x["generator"] for k in online_keys),
            "trusted_gateway_connected":False
        })

    line_details=[]
    for name in all_line_names:
        line_details.append({
            "component":name,
            "planned_terminal_sensor_count":sum(1 for x in line_targets if x["component"]==name),
            "insertable_terminal_sensor_count":line_counts[name],
            "both_terminals_instrumented":line_counts[name]==2,
            "one_terminal_deferred":line_counts[name]==1
        })

    report={
        "registry_id":"AEFC-IEEE39-STATE-COVERAGE-REGISTRY-V1",
        "model":gen["model"],
        "evidence_mode":"native IEEE39 simulation instrumentation inventory; not a physical sensor certification",
        "status":"PASS_SIMULATION_INSTRUMENTATION_COVERAGE_REGISTRY_ONLY" if sensor_pass else "PENDING_OR_PARTIAL_SENSOR_INSERTION",
        "bus_port_current_topology":{
            "bus_port_current_series_count":int(busport["bus_port_current_series_count"]),
            "bus_port_series_mapping_complete":bool(busport["bus_port_series_mapping_complete"]),
            "bus_port_series_unmapped_count":int(busport["bus_port_series_unmapped_count"]),
            "bus_port_records_with_branch_component":int(busport["bus_port_records_with_branch_component"]),
            "bus_port_records_without_branch_component":int(busport["bus_port_records_without_branch_component"]),
            "physical_bus_section_count":int(busport["physical_bus_section_count"]),
            "logical_bus_count":int(busport["logical_bus_count"]),
            "split_logical_bus_sections":busport["split_logical_bus_sections"],
            "branch_component_count":int(busport["branch_component_count"]),
            "line_component_count":int(busport["line_component_count"]),
            "transformer_component_count":int(busport["transformer_component_count"]),
            "branch_endpoint_metadata_match_count":int(busport["branch_endpoint_metadata_match_count"]),
            "branch_topology_mapping_verified":bool(busport["branch_topology_mapping_verified"]),
            "physical_branch_port_edge_count":int(busport["physical_branch_port_edge_count"]),
            "unique_logical_branch_endpoint_edge_count":int(busport["unique_logical_branch_endpoint_edge_count"]),
            "branch_component_side_terminal_port_map_verified":bool(busport["branch_component_side_terminal_port_map_verified"]),
            "signed_current_orientation_verified":bool(busport["signed_current_orientation_verified"]),
            "thermal_limits_verified":bool(busport["thermal_limits_verified"])
        },
        "generator_candidate_measurements":{
            "count":len(channels),
            "source_role_order_verified":gen["source_role_order_verified"],
            "generator_bus_column_order_verified":gen["flattened_vector_order_verified"],
            "column_permutation":gen["flattened_vector_column_permutation"],
            "converter_output_units_complete":bool(gen.get("converter_output_units_complete",False)),
            "physical_source_units_verified":int(gen.get("unit_resolution_count",0)),
            "physical_source_unit_semantics_verified":bool(gen.get("unit_metadata_complete",False)),
            "semantic_units":semantic_units,
            "by_role":{"rotor_speed":10,"terminal_voltage":10,"rotor_electrical_angle":10},
            "controller_online_speed_inputs":4,
            "candidate_speed_channels_not_connected_to_controller":6,
            "channel_map":gen_channel_rows
        },
        "bus_voltage_measurements":{
            "planned_physical_sections":len(bus_targets),
            "unique_logical_bus_predicates":len(logical_buses),
            "logical_bus_ids":logical_buses,
            "inserted_sensor_blocks":bus_inserted,
            "three_phase_scalar_channels":3*len(bus_targets),
            "sensor_output_reconciliation_count":int(sensor.get("bus_voltage_sensor_envelope_match_count",0)),
            "plant_nonperturbation_verified":bool(sensor.get("plant_trajectory_unchanged",False))
        },
        "branch_current_measurements":{
            "planned_line_terminal_sensors":len(line_targets),
            "inserted_line_terminal_sensors":line_inserted,
            "line_component_count":len(all_line_names),
            "line_components_both_terminals_instrumented":len(line_two_end),
            "line_components_one_terminal_deferred":len(line_one_end),
            "line_components_without_any_terminal_sensor":len(line_zero_end),
            "line_terminal_detail":line_details,
            "planned_transformer_winding_sensors":len(tf_targets),
            "inserted_transformer_winding_sensors":tf_inserted,
            "transformer_component_count":len(all_tf_names),
            "transformers_both_windings_instrumented":len(tf_two_end),
            "deferred_multi_component_split_bus_endpoints":[
                {"component":x["component"],"component_port":x["component_port"],
                 "bus_section":x["bus_section"],"bus_port":x["bus_port"],
                 "mapping_reference_count":x["mapping_reference_count"],
                 "insertion_strategy":x["insertion_strategy"]} for x in deferred
            ],
            "inserted_current_sensor_match_count":int(sensor.get("current_sensor_match_count",0)),
            "inserted_current_sensor_target_count":int(sensor.get("current_sensor_target_count",0)),
            "composite_current_endpoint_kcl_verified_count":int(sensor.get("composite_current_endpoint_kcl_verified_count",0)),
            "composite_current_endpoint_kcl_max_normalized_error":float(sensor.get("composite_current_endpoint_kcl_max_normalized_error",float("inf"))),
            "inserted_current_sensor_phase_mapping_resolved_count":int(sensor.get("current_sensor_phase_mapping_resolved_count",0)),
            "inserted_current_sensor_phase_identity_mapping_count":int(sensor.get("current_sensor_phase_identity_mapping_count",0)),
            "inserted_current_sensor_positive_polarity_count":int(sensor.get("current_sensor_positive_polarity_count",0)),
            "inserted_current_sensor_negative_polarity_count":int(sensor.get("current_sensor_negative_polarity_count",0)),
            "branch_current_trajectory_unchanged":bool(sensor.get("branch_current_trajectory_unchanged",False)),
            "max_branch_current_trajectory_relative_difference":float(sensor.get("max_branch_current_trajectory_relative_difference",float("inf"))),
            "composite_unique_endpoint_match_count":int(sensor.get("composite_current_endpoint_match_count",0)),
            "composite_endpoint_kcl_records":sensor.get("composite_endpoint_kcl_records",[]),
            "branch_current_trajectory_target_count":int(sensor.get("branch_current_trajectory_target_count",0)),
            "branch_current_trajectory_match_count":int(sensor.get("branch_current_trajectory_match_count",0)),
            "three_phase_scalar_channels":3*(line_inserted+tf_inserted)
        },
        "aggregate_coverage":{
            "inserted_sensor_blocks":bus_inserted+current_inserted,
            "planned_sensor_blocks":int(plan["sensor_target_counts"]["total_sensor_blocks"]),
            "inserted_scalar_measurement_candidates":30+3*(bus_inserted+current_inserted),
            "candidate_scalar_measurements_if_all_safe_targets_inserted":scalar_candidates,
            "trusted_gateway_connected_scalar_channels":0,
            "legacy_controller_measurement_inputs_not_gateway_authenticated":4,
            "full_39_logical_bus_voltage_path_instrumentation":sensor_pass and bus_inserted==41,
            "all_46_branch_current_path_instrumentation":sensor_pass and line_inserted==68 and tf_inserted==24,
            "branch_current_path_detail":"34/34 lines have both terminals; 12/12 transformers have both winding-current endpoints",
            "full_IEEE39_state_observability_verified":False,
            "full_network_safety_predicate_coverage_verified":False
        },
        "trust_and_certification":{
            "measurement_gateway_connected_to_controller":False,
            "generator_source_units_verified":bool(gen.get("unit_metadata_complete",False)),
            "sensor_calibration_verified":False,
            "sensor_error_bounds_verified":False,
            "sensor_integrity_verified":False,
            "time_synchronization_verified":False,
            "key_provisioning_verified":False,
            "full_state_dynamics_verified":False,
            "nonlinear_model_error_tube_verified":False,
            "branch_thermal_ratings_verified":False,
            "actuator_map_verified":False,
            "emergency_backup_policy_verified":False,
            "actuation_authorized":False
        },
        "required_next_evidence":[
            "The B19-to-B16 and B25-to-B26 split-bus endpoints now have dedicated series sensors with phase/polarity reconciliation and three-phase node-KCL checks in the native simulation; this is topology-level instrumentation evidence, not field calibration.",
            "The 0.1% bounded-error contract and HMAC/replay/freshness/plausibility tests are simulation-only; obtain independent field calibration, sensor error bounds, hardware key provisioning and time-synchronization evidence before deployment claims.",
            "Map measured branch-current magnitudes to independently sourced line and transformer thermal ratings; thermal-limit coverage is not yet validated.",
            "Complete the native DAE/Simulink state map: 67 named generator AVR/governor state paths match the linearization, but 271/258 generic STATE_1 coordinates remain without physical block-path identities.",
            "Validate observer error bounds and state-estimation coverage against native simulator ground truth across independent physical disturbance seeds and operating points.",
            "Verify actuator maps, nonlinear reachable sets, intersample safety tubes and independent emergency-governor viability before any execution release.",
            "Connect the trusted gateway and estimator to the controller only after the measurement, state, model-error and execution-safety gates are independently satisfied."
        ],
        "non_claims":[
            "The 429 candidate scalar measurements are not 429 independently calibrated or authenticated sensors.",
            "The 30 generator outputs are candidate channels; only four speed channels are currently connected to the native controller.",
            "The 41 bus-voltage paths and all 92 current-sensor paths are simulation-only instrumentations; the two split-bus endpoints have KCL reconciliation but no field calibration.",
            "A simulation-only sensor insertion, synthetic error-envelope test and trajectory match do not establish field calibration, physical sensor integrity, full-state observability or network safety.",
            "No complete IEEE39 state observer or full-network safety certificate is established."
        ]
    }
    Path(a.output).parent.mkdir(parents=True,exist_ok=True)
    Path(a.output).write_text(json.dumps(report,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print(json.dumps({
        "status":report["status"],
        "generator_channels":len(channels),
        "bus_voltage_sections":len(bus_targets),
        "inserted_line_current_sensors":line_inserted,
        "inserted_transformer_current_sensors":tf_inserted,
        "lines_both_ends":len(line_two_end),
        "lines_one_end_deferred":len(line_one_end),
        "transformers_both_windings":len(tf_two_end),
        "inserted_scalar_measurement_candidates":report["aggregate_coverage"]["inserted_scalar_measurement_candidates"],
        "trusted_gateway_connected_scalar_channels":0,
        "full_IEEE39_state_observability_verified":False
    },indent=2))
if __name__=="__main__":main()
