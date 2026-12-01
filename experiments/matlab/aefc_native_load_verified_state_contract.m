function [model,initialSet,status] = aefc_native_load_verified_state_contract(cfg)
% Load a REVIEWED native IEEE39 full-state envelope from immutable artifacts.
% A JSON flag alone is not a proof. The MAT model, online measurement
% contract, actuator map, backup policy, and independent evidence must agree.
% Until all premises exist, strict AEFC releases zero incremental Pref.
falseFlags={'full_network_variables_covered','safety_predicates_all_covered', ...
 'full_state_dynamics_verified','measurement_map_verified', ...
 'trusted_measurement_gateway_verified','source_mapping_verified', ...
 'unit_mapping_verified','sensor_calibration_verified','sensor_error_bounds_verified', ...
 'sensor_integrity_verified','time_sync_verified','actuator_map_verified', ...
 'actuator_limits_verified','intersample_reachability_verified', ...
 'intersample_derivative_bounds_verified','verified_emergency_policy', ...
 'backup_policy_verified','backup_policy_independent', ...
 'emergency_actuator_authority_verified','fallback_reachable_set_feasible', ...
 'deadline_and_solver_timeout_verified','original_governors_independently_certified'};
model=struct();
for k=1:numel(falseFlags),model.(falseFlags{k})=false;end
model.backup_policy_type='unverified';
model.solver_deadline_seconds=NaN;
initialSet=struct('center',[],'error',[],'coverage_verified',false);
status=-310;
if ~isstruct(cfg) || ~isfield(cfg,'fullstate_certificate_path')
    return;
end
path=char(cfg.fullstate_certificate_path);
if isempty(path) || exist(path,'file')~=2
    return;
end
try
    cert=jsondecode(fileread(path));
    if ~isfield(cert,'online_state_estimator') || ...
       ~isfield(cert,'sampled_reachable_tube') || ...
       ~isfield(cert,'intersample_reachable_tube') || ...
       ~isfield(cert,'backup') || ~isfield(cert,'actuator_interface')
        status=-311;return;
    end
    estimatorFlags={'coverage_verified','trusted_measurement_gateway_verified', ...
        'source_mapping_verified','unit_mapping_verified','sensor_calibration_verified', ...
        'sensor_error_bounds_verified','sensor_integrity_verified','time_sync_verified'};
    for k=1:numel(estimatorFlags)
        nm=estimatorFlags{k};
        if ~isfield(cert.online_state_estimator,nm) || ...
                ~logical(cert.online_state_estimator.(nm))
            status=-311;return;
        end
    end
    if ~logical(cert.sampled_reachable_tube.validated) || ...
       ~logical(cert.intersample_reachable_tube.validated)
        status=-311;return;
    end
    actuatorFlags={'actuator_map_verified','actuator_limits_verified'};
    for k=1:numel(actuatorFlags)
        nm=actuatorFlags{k};
        if ~isfield(cert.actuator_interface,nm) || ...
                ~logical(cert.actuator_interface.(nm))
            status=-311;return;
        end
    end
    backupFlags={'emergency_actuator_authority_verified', ...
        'fallback_reachable_set_feasible','deadline_and_solver_timeout_verified', ...
        'original_governors_independently_certified','backup_policy_verified', ...
        'backup_policy_independent'};
    for k=1:numel(backupFlags)
        nm=backupFlags{k};
        if ~isfield(cert.backup,nm) || ~logical(cert.backup.(nm))
            status=-311;return;
        end
    end
    preds=cert.required_predicates;
    if isempty(preds) || ~all(strcmp({preds.status},'verified'))
        status=-312;return;
    end
    if ~isfield(cert,'verified_native_mat_file') || ...
       isempty(cert.verified_native_mat_file) || ...
       ~isfield(cert,'verified_native_mat_sha256') || ...
       isempty(cert.verified_native_mat_sha256)
        status=-313;return;
    end
    p=char(cert.verified_native_mat_file);
    if exist(p,'file')~=2,status=-314;return;end
    fid=fopen(p,'rb');assert(fid>0);data=fread(fid,inf,'*uint8');fclose(fid);
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(data);digest=typecast(md.digest(),'uint8');
    sha=lower(reshape(dec2hex(digest,2).',1,[]));
    if ~strcmpi(sha,char(cert.verified_native_mat_sha256))
        status=-315;return;
    end
    obj=load(p,'model','initialSet');
    if ~isfield(obj,'model') || ~isfield(obj,'initialSet')
        status=-316;return;
    end
    mdl=obj.model;initial=obj.initialSet;
    for k=1:numel(falseFlags)
        nm=falseFlags{k};
        if ~isfield(mdl,nm) || ~logical(mdl.(nm))
            status=-317;return;
        end
    end
    if ~isfield(mdl,'backup_policy_type') || ...
            ~strcmpi(char(mdl.backup_policy_type),'zero_incremental_pref') || ...
            ~isfield(mdl,'solver_deadline_seconds') || ...
            ~isscalar(mdl.solver_deadline_seconds) || ...
            ~isfinite(mdl.solver_deadline_seconds) || ...
            mdl.solver_deadline_seconds<=0 || ...
            mdl.solver_deadline_seconds>=double(cfg.sample_time)
        status=-317;return;
    end
    if ~isstruct(initial) || ~isfield(initial,'coverage_verified') || ...
        ~logical(initial.coverage_verified) || ...
        ~isfield(initial,'center') || ~isfield(initial,'error')
        status=-318;return;
    end
    n=numel(initial.center);m=double(cfg.actuation_channels);
    if ~isfield(mdl,'H') || ~isfield(mdl,'B') || ...
        ~isequal(size(mdl.H),[double(cfg.observation_channels) n]) || ...
        ~isequal(size(mdl.B),[n m])
        status=-319;return;
    end
    model=mdl;initialSet=initial;status=1;
catch
    model=struct();
    for k=1:numel(falseFlags),model.(falseFlags{k})=false;end
    model.backup_policy_type='unverified';model.solver_deadline_seconds=NaN;
    initialSet=struct('center',[],'error',[],'coverage_verified',false);
    status=-320;
end
end
