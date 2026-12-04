function [estimate,nextGatewayState,status,diag] = aefc_native_trusted_interval_state_estimator( ...
        prior,model,u_previous,packet,gatewayState,contract,now_s,authKey,opts)
% Compose authenticated measurement ingress with the conditional interval observer.
% This function estimates only the model-defined state vector. It marks
% full-network coverage only when the independent full-network predicates
% and the gateway's full-network contract are all verified. It never
% authorizes actuation.
estimate=struct('center',[],'error',[],'coverage_verified',false, ...
    'model_state_coverage_verified',false,'full_network_coverage_verified',false, ...
    'channel_id',{{}},'unit',{{}},'timestamp_s',[],'sequence',[], ...
    'contract_id','','actuation_authorized',false);
nextGatewayState=gatewayState;
status=-400;
diag=struct('gateway_status',-10,'observer_status',-90, ...
    'full_network_coverage_verified',false,'reason','not evaluated', ...
    'gateway',struct(),'observer',struct());

[snapshot,acceptedState,gatewayDiag]=aefc_trusted_measurement_gateway( ...
    packet,gatewayState,contract,now_s,authKey);
diag.gateway=gatewayDiag;
diag.gateway_status=gatewayDiag.status;
if gatewayDiag.status~=1 || ~snapshot.valid
    status=-401;diag.reason='trusted measurement gateway rejected the packet';return;
end
% Once a packet is accepted, advance anti-replay memory even if a later
% observer/model check fails. This prevents reuse of an accepted packet.
nextGatewayState=acceptedState;

requiredFlags={'source_mapping_verified','unit_mapping_verified', ...
    'sensor_calibration_verified','sensor_error_bounds_verified', ...
    'sensor_integrity_verified','time_sync_verified', ...
    'trusted_measurement_gateway_verified','measurement_map_verified', ...
    'full_state_dynamics_verified'};
for k=1:numel(requiredFlags)
    nm=requiredFlags{k};
    if ~isfield(model,nm) || ~logical(model.(nm))
        status=-402;diag.reason=['observer prerequisite not verified: ' nm];return;
    end
end
if ~isfield(model,'measurement_channel_ids') || ~isfield(model,'measurement_units')
    status=-403;diag.reason='observer measurement map lacks channel IDs or units';return;
end
try
    modelIds=toCellText(model.measurement_channel_ids);
    modelUnits=toCellText(model.measurement_units);
    packetIds=toCellText(snapshot.channel_id);
    packetUnits=toCellText(snapshot.unit);
catch
    status=-403;diag.reason='invalid observer measurement map text fields';return;
end
if ~isequal(modelIds,packetIds) || ~isequal(modelUnits,packetUnits)
    status=-403;diag.reason='observer H rows do not match the authenticated channel/unit order';return;
end
if ~isstruct(prior) || ~isfield(prior,'coverage_verified') || ...
        ~logical(prior.coverage_verified)
    status=-404;diag.reason='prior state set is not coverage-certified';return;
end
mdl=model;
mdl.sensor_error=double(snapshot.error_bound(:));
[estimate,observerStatus,observerDiag]=aefc_native_interval_observer( ...
    prior,mdl,u_previous,snapshot.center,opts);
diag.observer=observerDiag;
diag.observer_status=observerStatus;
if observerStatus~=1
    status=-405;diag.reason='conditional interval observer rejected the model/measurement pair';return;
end
estimate.model_state_coverage_verified=true;
estimate.channel_id=snapshot.channel_id;
estimate.unit=snapshot.unit;
estimate.timestamp_s=snapshot.timestamp_s;
estimate.sequence=snapshot.sequence;
estimate.contract_id=snapshot.contract_id;
estimate.actuation_authorized=false;
fullNetwork=isfield(model,'full_network_variables_covered') && ...
    logical(model.full_network_variables_covered) && ...
    isfield(model,'safety_predicates_all_covered') && ...
    logical(model.safety_predicates_all_covered) && ...
    logical(snapshot.full_network_coverage_verified);
estimate.full_network_coverage_verified=fullNetwork;
estimate.coverage_verified=fullNetwork;
diag.full_network_coverage_verified=fullNetwork;
if fullNetwork
    status=1;diag.reason='authenticated measurement packet and full-network interval coverage verified';
else
    status=2;diag.reason='conditional model-state estimate only; full IEEE39 network coverage remains unverified';
end
end

function out=toCellText(x)
if ischar(x)
    out={x};
elseif isstring(x)
    out=cellstr(x(:));
elseif iscell(x)
    out=cell(size(x));
    for k=1:numel(x)
        if ischar(x{k}),out{k}=x{k};
        elseif isstring(x{k})&&isscalar(x{k}),out{k}=char(x{k});
        else,error('AEFC:StateEstimatorText','Invalid text field');end
    end
    out=out(:);
else
    error('AEFC:StateEstimatorText','Unsupported text field type');
end
end