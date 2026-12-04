# AEFC Trusted Online State Estimation and Verifiable Safe Execution — Simulation V1

## 1. Scope and claim boundary

This experiment validates a software-level trusted-ingress, interval-estimation, and fail-closed execution chain on an **8-state synthetic affine CPS surrogate**. It is a simulation-only benchmark. It is not a physical power-system experiment, not the IEEE39 nonlinear DAE, and not evidence of field sensor calibration or real-grid safety certification.

The primary run is GitHub Actions run [46566940671](https://github.com/startkz/AEFC/actions/runs/46566940671), source commit `5a52b848a0a8249ae62d55c0aa9626a7eee01ace`, artifact [15448781564](https://github.com/startkz/AEFC/actions/runs/46566940671/artifacts/15448781564). MATLAB R2024b completed the simulation workflow successfully.

## 2. Implemented chain

1. **Trusted measurement gateway:** HMAC-SHA256 payload binding, contract/channel/source/calibration identity, timestamps, sequence numbers, freshness, replay, plausibility, rate, and error-bound checks.
2. **Trusted interval state estimator:** the authenticated snapshot is bound to observer channel IDs and units; the observer propagates a prior interval and intersects it with measurement slabs. Partial coverage cannot be promoted to full coverage.
3. **Trusted-estimate execution adapter:** `aefc_native_trusted_estimate_safe_execution.m` consumes the same estimate and gateway/observer diagnostics. It does not accept an independent raw measurement input. It requires full surrogate-state coverage, checks the sampled robust execution contract, then checks the derivative-bounded intersample hold tube.
4. **Fail-closed behavior:** rejected packets do not update gateway replay memory; the simulation propagates the prior under the declared model and applies zero incremental control for that sample. A command is not released if the trust, coverage, sampled constraint, hold-tube, or deadline gate fails.

## 3. Simulation protocol

- State model: 8-state discrete affine CPS surrogate, 4 measured channels, 4 control inputs.
- Paired seeds: 20; 30 samples per trial; sample interval 0.02 s.
- Scenarios: clean packets and one packet modified after HMAC generation at the first sample.
- Methods: AEFC-Trusted, Unauthenticated-Raw, and Supervisor-Only.
- Safety box: `[-0.5, 0.5]^8`; backup: zero incremental control.
- Metrics: tracking RMSE, final state norm, recovery step (state norm at or below 0.08 and remaining below), state-interval coverage, HMAC rejection, false state acceptance, sampled safety violations, command releases, control effort, and robust margin.

## 4. Results

Values below are means over 20 paired seeds. RMSE and final-state confidence intervals use the normal 95% half-width reported in `summary.csv`.

| Scenario | Method | Tracking RMSE (mean ± SD) | 95% CI half-width | Final state norm | State coverage | HMAC rejection | False state accepts |
|---|---|---:|---:|---:|---:|---:|---:|
| Clean | AEFC-Trusted | 0.026611 ± 0.000494 | 0.000217 | 0.005010 | 1.000 | N/A | 0 |
| Clean | Unauthenticated-Raw | 0.026609 ± 0.000496 | 0.000217 | 0.005020 | 1.000 | N/A | 0 |
| Clean | Supervisor-Only | 0.062989 ± 0.001133 | 0.000497 | 0.096992 | N/A | N/A | 0 |
| HMAC-Tamper | AEFC-Trusted | 0.031114 ± 0.000571 | 0.000250 | 0.005009 | 1.000 | 1.000 | 0 |
| HMAC-Tamper | Unauthenticated-Raw | 0.028419 ± 0.000485 | 0.000213 | 0.005019 | 0.9667 | 0.000 | 1 |
| HMAC-Tamper | Supervisor-Only | 0.062989 ± 0.001133 | 0.000497 | 0.096992 | N/A | 0.000 | 0 |

Interpretation:

- Under clean measurements, AEFC-Trusted and Unauthenticated-Raw are numerically equivalent in this surrogate; both outperform the zero-incremental-control Supervisor-Only reference on the chosen tracking metric.
- Under the packet-tampering scenario, AEFC-Trusted rejects the modified packet in all 20 trials, has no false state acceptance, and retains 100% truth inclusion among accepted intervals. The raw baseline accepts one false state in each trial and its accepted-interval coverage falls to 96.67%.
- The trusted method incurs a small tracking-RMSE cost relative to the raw baseline because it deliberately holds the incremental command for the rejected sample. The experiment therefore supports the integrity/coverage and fail-closed claims, **not a tracking-superiority claim under this single-packet attack**.
- No sampled safety-box violations were observed in any method in this experiment.

## 5. Intersample boundary stress

The boundary case deliberately makes the one-step sampled contract feasible while the derivative-bounded hold tube crosses the safe-set boundary:

| Check | Result |
|---|---:|
| Sampled contract status | 1 (pass) |
| Sampled margin | +0.02485 |
| Hold-tube status | -93 (reject) |
| Hold-tube margin | -0.09 |
| Integrated trusted-execution status | -320 (reject) |
| Command released | No |

This verifies that the execution adapter does not treat sampled-state feasibility as sufficient for a hold interval. It is a synthetic reachability stress test, not a nonlinear IEEE39 DAE reachability proof.

## 6. Related IEEE39 Simulink/Simscape evidence retained in the package

The package also retains earlier simulation artifacts because they establish the provenance and limits of the IEEE39 model-side measurement work:

- **Bus16 sensor-insertion pilot:** simulated voltage/current sensor traces reconcile with native Simscape logs; the no-sensor and sensor-inserted plant trajectories differ only at numerical-noise scale. This is signal-path evidence, not sensor calibration or full-grid coverage.
- **Bus16 fault-recovery pilot v7:** two-seed exploratory simulation; both methods recover under the selected pilot predicate. The corrected audit reports zero full-state-certified samples, and does not establish recovery superiority.
- **Network mapping:** the latest audit maps 123 bus-port current series to 46 branch components (34 lines and 12 transformers), with endpoint metadata matching. Side-terminal mapping, signed-current orientation, and thermal limits remain unverified.
- **Online measurement inventory:** the native model has four online controller measurement channels (generator rotor-speed channels). Bus voltage and branch/transformer current records are offline Simscape logs, not online controller measurements.
- **Generator bus runtime probe:** 30 candidate generator channels were captured, but source-role ordering and flattened-vector ordering were not verified, unit metadata was empty, and the generator bus was not connected to the controller.
- **Observability:** the local linearized 285-state analysis does not verify a full-network online observer or nonlinear DAE reachability.

## 7. Remaining promotion blockers

The full IEEE39 safety-promotion gate remains **BLOCKED**. The synthetic benchmark must not be presented as a substitute for the missing IEEE39 evidence:

1. Native full-state inventory and complete online measurement map.
2. Verified source roles, channel order, units, calibration, error bounds, integrity, and time synchronization.
3. Trusted gateway physically/similarly connected to the controller input path.
4. Full-state observer error-set coverage and model-residual bounds.
5. Validated sampled and intersample reachable tubes for the nonlinear DAE.
6. Complete actuator/governor limits and independently verified zero-incremental-Pref backup viability.
7. Independent multi-method recovery holdout under common fault exposure and safety predicates.

The controller's trusted-gateway guard remains private and immutable, and strict mode remains fail-closed until those conditions are satisfied.

## 8. Reproduction

From the repository root in MATLAB R2024b, run:

```matlab
addpath('experiments/matlab');
aefc_run_trusted_online_sim_suite_v1
```

The generated output directory is `results/trusted_online_state_estimation_v1/`. The CI artifact contains source files, test functions, configuration, CSV tables, JSON summaries, plots, and the MAT result file.
