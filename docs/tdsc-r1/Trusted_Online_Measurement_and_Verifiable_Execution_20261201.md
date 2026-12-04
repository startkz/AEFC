# Trusted Online Measurement and Verifiable Execution — 2026-12-01

## 1. Objective and claim boundary

The objective is to convert native IEEE39 physical measurement evidence into a bounded, freshness-checked, authenticated online measurement snapshot, then use only a reviewed full-state estimate and a verified execution contract to authorize additional Pref corrections.

The current implementation is a **partial measurement-ingress prototype**. It is not a full IEEE39 state estimator, does not establish full-network safety, and does not authorize actuation.

## 2. Existing measurement evidence

### 2.1 Generator measurement candidates

The native model exposes ten per-generator Bus Creators. Static port-connectivity inspection establishes this input order for each generator:

1. Rotor velocity
2. Terminal voltage
3. Rotor electrical angle

The Measurements subsystem currently selects only the ten mGenX.w and ten mGenX.Vt fields. Rotor electrical angle is present in each per-generator Bus Creator but is not selected by the existing Measurements sink.

The named runtime probe preserves original Bus Creator names and plant/controller wiring while branching each per-generator bus to a temporary Dataset sink. It compares the ordered 30 scalar channels with the existing top-level Generators output. Exact runtime field names, units, and flattened order must be confirmed by a successful run before activation.

### 2.2 Bus16 pilot sensors

The Bus16 pilot inserted:
- one three-phase Line Voltage Sensor at Bus16_1;
- one three-phase Current Sensor in series at B16–B17 terminal 1.

The two pilot runs 46380232349 and 46379977111 reconciled sensor signals with native Simscape records. The sensor insertion did not measurably perturb the plant trajectory.

**Sampling qualification:** the saved Bus16 pilot artifact contains 481 samples over 0–8 s for each sensor-output trace, corresponding to 60 Hz sampling. The native Simscape B16–B17 current record contains 12,001 samples over the same interval (approximately 1,440 Hz). The sensor-output Nyquist frequency is therefore 30 Hz, below the 60 Hz fundamental. The existing reconciliation establishes sample-instant correspondence only; it does not reconstruct the AC waveform, cycle RMS, positive-sequence phasors, or a thermal-current quantity. The voltage/current converter output-unit fields are also blank in the saved pilot artifact. Until higher-rate acquisition, anti-aliasing, and validated RMS/phasor extraction are implemented, these six Bus16 channels must be treated as instantaneous samples and must not be used as RMS voltage or branch-thermal safety predicates.

This is evidence for signal-path correctness and numerical reconciliation only. It does **not** establish real sensor calibration, physical measurement uncertainty, sensor-origin authentication, or full-grid measurement coverage.

### 2.3 Partial channel set

The current measurement contract lists 36 candidate channels:
- 30 generator channels (10 generators × speed, terminal voltage, rotor angle);
- 3 Bus16 voltage phases;
- 3 B16–B17 current phases.

The contract is stored at configs/ieee39_trusted_measurement_contract_v1.json. Runtime units, calibration identifiers, per-channel error bounds, plausibility ranges, rate bounds, and age limits remain unset. All activation flags remain false.

## 3. Trusted measurement gateway

The MATLAB implementation consists of:

- aefc_measurement_packet_hmac.m
- aefc_verify_measurement_packet_hmac.m
- aefc_trusted_measurement_gateway.m
- aefc_trusted_measurement_gateway_selftest.m

The canonical HMAC-SHA256 payload binds channel IDs, source IDs, IEEE-754 value/time representations, sequence numbers, validity flags, and calibration IDs. The key is passed externally; no production key is stored in source control.

The gateway performs:
1. exact channel-set and duplicate-ID validation;
2. HMAC verification;
3. source and calibration identity checks;
4. finite-value and validity checks;
5. plausibility-range checks;
6. freshness, future-skew, and cross-channel-skew checks;
7. monotonic timestamp and anti-replay sequence checks;
8. slew-rate checks against the declared physical rate envelope;
9. construction of per-channel intervals [y-epsilon, y+epsilon].

Acceptance is atomic across the configured channel set. A rejected packet leaves the previous accepted memory unchanged.

A packet HMAC proves integrity between the signing point and the verifier under the key-management assumptions. It does not prove that the physical sensor itself is uncompromised. Production use requires per-sensor or per-trust-domain key provisioning, protected storage, key rotation/revocation, and a documented acquisition trust boundary.

## 4. Controller and execution-chain hardening

AEFCNativeController.m now has TrustedMeasurementInputConnected, defaulting to false. In strict mode, unless the trusted measurement gateway is connected and a reviewed certificate is loaded, the controller:
- returns zero additional Pref correction;
- does not update its belief or actor parameters from raw measurements;
- does not promote the four-speed surrogate backup to an emergency policy.

Strict execution uses zero incremental Pref as the only candidate backup, meaning the original governor references are retained. This is a fail-closed command, not a proof that the original governors are safe.

The full-state execution path now requires explicit evidence flags for:
- trusted gateway, source/unit mapping, calibration, sensor-error bounds, integrity, and time synchronization;
- complete native state and safety-predicate coverage;
- full-state dynamics and sampled/intersample reachability;
- actuator mapping and actuator limits;
- independent backup policy, emergency authority, fallback feasibility, original-governor certification, and solver deadline/timeout.

The certificate loader also checks the hash of the reviewed native MAT artifact and requires the certificate JSON, MAT model flags, and initial interval set to agree.

## 5. Execution semantics

The intended execution transaction is:

1. Receive one complete signed measurement packet.
2. Reject the entire packet if any identity, integrity, freshness, calibration, range, or rate check fails.
3. Construct bounded measurement intervals.
4. Update the online interval observer only if the measurement contract is valid.
5. Compute a candidate action under the robust sampled-state constraints.
6. Check the independent zero-incremental-Pref backup policy and actuator constraints.
7. Verify the intersample reachable tube over the hold interval.
8. Verify that the solver completed before the certified deadline.
9. Release the candidate only if every premise and check passes; otherwise output zero incremental Pref.

A partial 36-channel snapshot cannot satisfy the full-network state-coverage predicate by itself.

## 6. Tests and evidence status

The gateway protocol selftest uses a synthetic test-only key and synthetic channel contract. It covers nominal acceptance, bounded interval containment, HMAC tampering, replay, stale/future timestamps, invalid samples, source/calibration mismatch, range violations, slew violations, missing channels, and unverified-contract rejection.

The certified-execution selftest uses a synthetic 12-state system. It tests fail-closed behavior for missing full-state coverage, missing trusted gateway evidence, unverified backup provenance, surrogate backup input, and solver timeout. These are software-contract tests, not IEEE39 physical safety evidence.

## 7. Activation blockers

The following conditions remain mandatory before any strict AEFC actuation:

1. Complete and pass the native runtime capture of the 30 generator channels, including exact field names, order, and units.
2. Confirm units and channel identity for the six Bus16 pilot sensor outputs.
3. Calibrate the sensors or justify a bounded measurement-error model; near-zero Simscape reconciliation error must not be used as a physical sensor error bound.
4. Establish channel-specific plausibility ranges, rate bounds, age/skew bounds, and calibration IDs from independent evidence.
5. Provision and audit the HMAC key lifecycle and sensor/acquisition trust boundary.
6. Connect the gateway to an independent online monitor and verify its actual Simulink signal wiring.
7. Complete the full nonlinear DAE state inventory and measurement map, including algebraic variables and branch loading predicates.
8. Validate the observer error set and sampled/intersample reachable tubes against the native plant.
9. Independently certify actuator authority, governor/Pref limits, zero-incremental-Pref backup feasibility, and solver deadline behavior.
10. Re-run the full-state promotion gate and the six-method independent physical recovery holdout.

## 8. Current certification decision

- Measurement candidate inventory: partial.
- Bus16 sensor signal reconciliation: passed.
- Trusted gateway implementation: present; MATLAB selftest pending.
- Generator named runtime mapping: pending successful CI.
- Sensor calibration and error bounds: not verified.
- HMAC key provisioning and sensor-origin authentication: not verified.
- Gateway-to-controller wiring: not connected.
- Full-state observer coverage: not verified.
- Actuator and independent backup certification: not verified.
- Full IEEE39 safety certification: **BLOCKED**.
- Strict additional Pref actuation: **DISABLED**.
