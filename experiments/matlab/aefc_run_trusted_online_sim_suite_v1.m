function aefc_run_trusted_online_sim_suite_v1
% Single entry point for all reproducible synthetic simulation tests.
addpath('experiments/matlab');
fprintf('SUITE 1/8: trusted measurement gateway protocol.\\n');
aefc_trusted_measurement_gateway_selftest;
fprintf('SUITE 2/8: trusted interval state estimator integration.\\n');
aefc_native_trusted_interval_state_estimator_selftest;
fprintf('SUITE 3/8: partial observed-state envelope.\\n');
aefc_ieee39_partial_state_envelope_selftest;
fprintf('SUITE 4/8: Simulink gateway System object.\\n');
aefc_trusted_measurement_gateway_block_selftest;
fprintf('SUITE 5/8: Simulink partial-state monitor System object.\\n');
aefc_ieee39_partial_state_monitor_block_selftest;
fprintf('SUITE 6/8: sampled robust execution and fail-closed cases.\\n');
aefc_native_certified_step_selftest;
fprintf('SUITE 7/8: trusted estimate to safe execution adapter.\\n');
aefc_native_trusted_estimate_safe_execution_selftest;
fprintf('SUITE 8/8: paired online estimation and execution simulation.\\n');
aefc_trusted_online_state_estimation_experiment_v1;
fprintf('AEFC TRUSTED ONLINE SIMULATION SUITE PASS.\\n');
end