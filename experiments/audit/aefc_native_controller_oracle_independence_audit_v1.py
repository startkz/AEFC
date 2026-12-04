#!/usr/bin/env python3
"""Static audit of online controller provenance and fail-closed certification gates."""
from pathlib import Path
import json
import re

ROOT = Path(".")
CTRL = ROOT / "experiments/matlab/AEFCNativeController.m"
STEP = ROOT / "experiments/matlab/aefc_native_certified_execution_step.m"
CONTRACT = ROOT / "experiments/matlab/aefc_native_full_state_contract.m"
LOADER = ROOT / "experiments/matlab/aefc_native_load_verified_state_contract.m"
OUT = ROOT / "results/ieee39_safety_mapping/native_controller_oracle_independence_audit_v1.json"

def read(path):
    assert path.is_file(), f"missing source {path}"
    return path.read_text(encoding="utf-8")

ctrl, step, contract, loader = map(read, (CTRL, STEP, CONTRACT, LOADER))
ctrl_code = "\n".join(line.split("%", 1)[0] for line in ctrl.splitlines())

forbidden = [
    r"\bcleanBelief\b", r"\battackIdentity\b", r"\battack_id\b", r"\btrue_attack\b",
    r"\bisAttacked\b", r"\bgroundTruthAttack\b", r"\battackLabel\b", r"\btrueState\b",
    r"\bx_true\b", r"\bloggedState\b", r"simscape\.logging", r"getSimulationLog",
    r"Simulink\.SimulationOutput", r"\bScenarioCode\b", r"\bSeed\b",
]
hits = [pat for pat in forbidden if re.search(pat, ctrl_code, re.I)]
assert not hits, {"online_controller_forbidden_dependencies": hits}
assert re.search(r"function\s+\[uShield,diagOut\]\s*=\s*stepImpl\(obj,localPhysical,packet\)", ctrl)
assert re.search(r"numel\(zNative\)\s*==\s*4", ctrl)
assert re.search(r"numel\(packet\)\s*==\s*67", ctrl)
assert re.search(r"ExploratoryMode\s*=\s*false", ctrl)
private_guard = re.search(r"properties\s*\(\s*Constant\s*,\s*Access\s*=\s*private\s*\)(.*?)\nend", ctrl, re.S)
assert private_guard and re.search(r"TrustedMeasurementInputConnected\s*=\s*false", private_guard.group(1))
public_nontunable = re.search(r"properties\s*\(\s*Nontunable\s*\)(.*?)\nend", ctrl, re.S)
assert public_nontunable and not re.search(r"TrustedMeasurementInputConnected", public_nontunable.group(1))
assert "aefc_native_certified_execution_step" in ctrl
assert "aefc_trusted_measurement_gateway(" not in ctrl_code
assert "if logical(obj.ExploratoryMode)" in ctrl_code

gate_start = ctrl.find("if ~logical(obj.ExploratoryMode)")
gate_end = ctrl.find("c=obj.cfg;", gate_start)
assert gate_start >= 0 and gate_end > gate_start
strict_gate = ctrl[gate_start:gate_end]
assert "TrustedMeasurementInputConnected" in strict_gate
assert "uShield=zeros(4,1);" in strict_gate
assert "return;" in strict_gate

for token in (
    "full_network_variables_covered", "safety_predicates_all_covered",
    "full_state_dynamics_verified", "measurement_map_verified",
    "trusted_measurement_gateway_verified", "intersample_reachability_verified",
    "intersample_derivative_bounds_verified", "verified_emergency_policy",
):
    assert token in step, token
assert "status=-90" in contract or "status = -90" in contract

false_flag_match = re.search(r"falseFlags\s*=\s*\{(.*?)\};", loader, re.S)
assert false_flag_match, "certificate loader must declare default-false proof flags"
default_false_flags = set(re.findall(r"'([^']+)'", false_flag_match.group(1)))
required_false_flags = {
    "full_network_variables_covered", "safety_predicates_all_covered",
    "full_state_dynamics_verified", "measurement_map_verified",
    "trusted_measurement_gateway_verified", "source_mapping_verified",
    "unit_mapping_verified", "sensor_calibration_verified",
    "sensor_error_bounds_verified", "sensor_integrity_verified",
    "time_sync_verified", "actuator_map_verified", "actuator_limits_verified",
    "intersample_reachability_verified", "intersample_derivative_bounds_verified",
    "verified_emergency_policy", "backup_policy_verified", "backup_policy_independent",
    "emergency_actuator_authority_verified", "fallback_reachable_set_feasible",
    "deadline_and_solver_timeout_verified", "original_governors_independently_certified",
}
assert required_false_flags.issubset(default_false_flags), sorted(required_false_flags-default_false_flags)
assert re.search(
    r"for\s+k\s*=\s*1:numel\(falseFlags\)\s*,\s*model\.\(falseFlags\{k\}\)\s*=\s*false\s*;\s*end",
    loader,
), "all loader proof flags must default to false"

report = {
    "status": "PASS_NO_ATTACK_TRUTH_OR_CLEAN_SHADOW_DEPENDENCY",
    "controller_source": str(CTRL),
    "online_step_signature": "stepImpl(obj,localPhysical,packet)",
    "online_physical_measurement_channels": 4,
    "online_packet_fields": 67,
    "forbidden_attack_truth_and_offline_shadow_references": [],
    "exploratory_mode_default": False,
    "trusted_measurement_gateway_wired": False,
    "trusted_gateway_guard_private_immutable": True,
    "strict_mode_fails_closed_until_gateway_is_wired": True,
    "strict_unconnected_gateway_output": "zero incremental Pref",
    "strict_mode_uses_full_state_certified_execution_step_when_ready": True,
    "full_state_contract_requires": {
        "full_network_variables_covered": True,
        "safety_predicates_all_covered": True,
        "full_state_dynamics_verified": True,
        "measurement_map_verified": True,
        "intersample_reachability_verified": True,
        "intersample_derivative_bounds_verified": True,
        "verified_emergency_policy": True,
    },
    "certificate_loader_defaults_all_coverage_flags_false": True,
    "original_governors_certified": False,
    "full_network_safety_certified": False,
    "interpretation": (
        "Static source inspection only. The online controller has no cleanBelief, attack-identity label, "
        "true-state, or offline Simscape-log dependency. The HMAC/freshness/calibration gateway exists "
        "as a separately tested ingress module but is not yet wired into the controller; the current "
        "physical controller input remains four rotor-speed channels. The gateway guard is private and immutable, "
        "so a model parameter cannot bypass the missing input port. Strict mode therefore refuses "
        "additional Pref corrections until a complete independently validated full-state certificate exists. "
        "This audit does not establish physical safety."
    ),
}
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, indent=2))
