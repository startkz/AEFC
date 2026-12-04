function [command,nextMemory,diag] = aefc_native_certified_execution_step(memory, ...
        model,previous_command,measurement,proposal,backup,options)
% Fail-closed full-state execution transaction.
% A release requires a verified online measurement gateway, calibrated
% error bounds, a complete state/actuator map, sampled and intersample
% reachability, and an independently verified emergency policy.
% No offline Simulink logs, attack labels, or hidden plant states are read.
command=zeros(numel(proposal),1);
nextMemory=memory;
diag=struct('status',-210,'observer_status',-90,'solver_status',-90, ...
    'certified',false,'backup_executed',false,'margin',NaN, ...
    'input_authorized',false,'full_state_covered',false, ...
    'intersample_safe',false,'n_state_dimensions',0, ...
    'deadline_s',NaN,'elapsed_s',0,'deadline_met',false, ...
    'backup_policy_verified',false,'measurement_trust_verified',false);
if ~isstruct(model),return;end
required={
 'full_network_variables_covered'
 'safety_predicates_all_covered'
 'full_state_dynamics_verified'
 'measurement_map_verified'
 'trusted_measurement_gateway_verified'
 'source_mapping_verified'
 'unit_mapping_verified'
 'sensor_calibration_verified'
 'sensor_error_bounds_verified'
 'sensor_integrity_verified'
 'time_sync_verified'
 'actuator_map_verified'
 'actuator_limits_verified'
 'intersample_reachability_verified'
 'intersample_derivative_bounds_verified'
 'verified_emergency_policy'
 'backup_policy_verified'
 'backup_policy_independent'
 'emergency_actuator_authority_verified'
 'fallback_reachable_set_feasible'
 'deadline_and_solver_timeout_verified'
 'original_governors_independently_certified'};
for k=1:numel(required)
    if ~isfield(model,required{k}) || ~logical(model.(required{k}))
        return;
    end
end
diag.measurement_trust_verified=true;
diag.backup_policy_verified=true;
if ~isfield(options,'solver_deadline_seconds') || ...
        ~isnumeric(options.solver_deadline_seconds) || ...
        ~isscalar(options.solver_deadline_seconds) || ...
        ~isfinite(options.solver_deadline_seconds) || ...
        options.solver_deadline_seconds<=0 || ...
        ~isfield(model,'solver_deadline_seconds') || ...
        ~isfinite(model.solver_deadline_seconds) || ...
        options.solver_deadline_seconds>model.solver_deadline_seconds
    diag.status=-211;return;
end
diag.deadline_s=double(options.solver_deadline_seconds);
if ~isfield(model,'backup_policy_type') || ...
        ~strcmpi(char(model.backup_policy_type),'zero_incremental_pref') || ...
        any(~isfinite(double(backup(:)))) || any(abs(double(backup(:)))>1e-12)
    diag.status=-212;diag.backup_policy_verified=false;return;
end
if ~isstruct(memory) || ~isfield(memory,'coverage_verified') || ...
        ~logical(memory.coverage_verified) || ...
        ~isfield(options,'roundoff_inflation') || ...
        ~(isnumeric(options.roundoff_inflation) && ...
          isscalar(options.roundoff_inflation) && ...
          isfinite(options.roundoff_inflation) && ...
          options.roundoff_inflation>0)
    diag.status=-213;return;
end

t0=tic;
if toc(t0)>diag.deadline_s
    diag.status=-250;return;
end
[est,ostatus,~]=aefc_native_interval_observer( ...
    memory,model,previous_command,measurement,options);
diag.observer_status=ostatus;
if ostatus~=1
    diag.status=-220;diag.elapsed_s=toc(t0);diag.deadline_met=diag.elapsed_s<=diag.deadline_s;return;
end
nextMemory=est;
diag.n_state_dimensions=numel(est.center);
diag.full_state_covered=true;
if toc(t0)>diag.deadline_s
    diag.status=-250;diag.elapsed_s=toc(t0);diag.deadline_met=false;return;
end

% Only the separately certified zero-incremental-Pref backup is accepted.
% The four-speed surrogate proposal is never re-labelled as a backup.
verifiedBackup=zeros(numel(proposal),1);
[proposal_safe,solverStatus,margin,~]=aefc_native_full_state_contract( ...
    est,model,proposal,verifiedBackup,options);
diag.solver_status=solverStatus;
diag.margin=margin;
if solverStatus<=0
    diag.status=-230;diag.elapsed_s=toc(t0);diag.deadline_met=diag.elapsed_s<=diag.deadline_s;return;
end
if toc(t0)>diag.deadline_s
    diag.status=-250;diag.elapsed_s=toc(t0);diag.deadline_met=false;return;
end
[holds,holdMargin,~]=aefc_native_hold_reachability(est,model,proposal_safe);
if ~holds
    diag.status=-240;diag.intersample_safe=false;diag.margin=holdMargin;
    diag.elapsed_s=toc(t0);diag.deadline_met=diag.elapsed_s<=diag.deadline_s;return;
end
if toc(t0)>diag.deadline_s
    diag.status=-250;diag.elapsed_s=toc(t0);diag.deadline_met=false;return;
end
command=proposal_safe;
diag.certified=true;
diag.input_authorized=true;
diag.intersample_safe=true;
diag.margin=min(margin,holdMargin);
diag.backup_executed=(solverStatus==2 || solverStatus==3);
diag.status=solverStatus;
diag.elapsed_s=toc(t0);
diag.deadline_met=diag.elapsed_s<=diag.deadline_s;
if ~diag.deadline_met
    command=zeros(numel(proposal),1);
    diag.certified=false;diag.input_authorized=false;
    diag.intersample_safe=false;diag.status=-250;
end
end
