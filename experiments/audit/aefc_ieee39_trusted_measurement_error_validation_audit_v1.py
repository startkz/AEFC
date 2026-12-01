#!/usr/bin/env python3
import json
from pathlib import Path
p=Path("results/ieee39_trusted_measurement_error_validation_v1/trusted_measurement_error_validation_v1.json")
d=json.loads(p.read_text(encoding="utf-8"))
assert d["status"]=="PASS_SIMULATION_ONLY_GATEWAY_AND_DIRECT_MEASUREMENT_INTERVAL_COVERAGE"
assert d["sensor_block_count"]==133
assert d["current_sensor_count"]==92
assert d["scalar_channel_count"]==429
assert d["generator_candidate_channel_count"]==30
assert d["generator_source_unit_metadata_verified"] is True
assert d["generator_semantic_unit_mapping_verified"] is True
assert d["trusted_gateway_connected_channels"]==0
assert d["sample_count"]>=2
assert d["accepted_gateway_packet_count"]==d["sample_count"]
assert d["direct_measurement_interval_coverage_count"]==d["scalar_channel_count"]*d["sample_count"]
assert abs(d["direct_measurement_interval_coverage_rate"]-1.0)<1e-12
assert d["max_injected_error_to_bound_ratio"]<=0.5000001
assert d["tampered_packet_status"]==-13
assert d["replayed_packet_status"]==-16
assert d["stale_packet_status"]==-15
assert d["implausible_packet_status"]==-18
assert d["state_estimator_status"]==-402
assert d["state_estimator_gateway_status"]==1
assert d["full_state_estimate_emitted"] is False
assert d["full_network_coverage_verified"] is False
assert d["actuation_authorized"] is False
assert d["deployment_evidence"]["physical_sensor_calibration_verified"] is False
assert d["deployment_evidence"]["physical_sensor_error_bounds_verified"] is False
print(json.dumps({
 "status":d["status"],
 "channels":d["scalar_channel_count"],
 "samples":d["sample_count"],
 "interval_coverage_rate":d["direct_measurement_interval_coverage_rate"],
 "max_error_to_bound_ratio":d["max_injected_error_to_bound_ratio"],
 "tamper_status":d["tampered_packet_status"],
 "replay_status":d["replayed_packet_status"],
 "stale_status":d["stale_packet_status"],
 "plausibility_status":d["implausible_packet_status"],
 "state_estimator_fail_closed_status":d["state_estimator_status"],
 "full_state_estimate_emitted":d["full_state_estimate_emitted"],
 "actuation_authorized":d["actuation_authorized"]
},indent=2))
