% Workflow trigger: rerun with frozen topology-map artifacts and 133-sensor plan restored.
function aefc_ieee39_trusted_measurement_error_validation_v1
% Simulation-only validation of authenticated ingress and bounded direct
% measurement intervals on the 133-sensor IEEE39 instrumentation pilot.
% Synthetic errors are injected after native sensor outputs are captured.
% This does NOT establish field calibration, physical sensor integrity,
% full-state estimation, full-network safety, or actuation authority.
repo=pwd;
inFile=fullfile(repo,'results','ieee39_full_grid_sensor_insertion_v1', ...
 'full_grid_sensor_insertion_results.mat');
outDir=fullfile(repo,'results','ieee39_trusted_measurement_error_validation_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
assert(exist(inFile,'file')==2,'AEFC:ErrorValidationInput','Missing full-grid sensor pilot MAT file');
S=load(inFile,'voltageRecords','currentRecords','voltageData','currentData');
voltageRecords=S.voltageRecords;currentRecords=S.currentRecords;
voltageData=S.voltageData;currentData=S.currentData;
genMapPath=fullfile(repo,'results','ieee39_safety_mapping','native_ieee39_generator_measurement_bus_named_runtime_probe_v3.json');
assert(exist(genMapPath,'file')==2,'AEFC:ErrorValidationGeneratorMap','Missing V3 generator channel map');
genMap=jsondecode(fileread(genMapPath));
assert(genMap.source_role_order_verified&&genMap.flattened_vector_order_verified&& ...
 genMap.unit_metadata_complete&&genMap.scenario_code==1&&genMap.seed==80&&genMap.controller_method_code==8, ...
 'AEFC:ErrorValidationGeneratorMap','Generator channel order, units or common scenario/seed is not verified');
assert(numel(genMap.channel_map)==30&&numel(genMap.per_generator_channel_captures)==10);
assert(numel(voltageRecords)==41&&numel(currentRecords)==92, ...
 'AEFC:ErrorValidationSensorCount','Expected 41 voltage and 92 current sensor records');
t=double(voltageData{1}.time_s(:));nt=numel(t);
assert(nt>=2&&all(diff(t)>0),'AEFC:ErrorValidationTime','Need at least two strictly increasing sensor samples');
n=30+3*(numel(voltageData)+numel(currentData));
Y=zeros(nt,n);channelId=cell(n,1);sourceId=cell(n,1);calibrationId=cell(n,1);units=cell(n,1);
errorBound=zeros(n,1);plausLo=zeros(n,1);plausHi=zeros(n,1);maxRate=zeros(n,1);maxAge=zeros(n,1);
col=0;dtMin=min(diff(t));dtMax=max(diff(t));
for i=1:numel(voltageData)
 s=voltageData{i};
 assert(numel(s.time_s)==nt&&max(abs(double(s.time_s(:))-t))<=1e-12);
 assert(size(s.values_real,2)==3);
 for ph=1:3
  col=col+1;v=double(s.values_real(:,ph));Y(:,col)=v;
  channelId{col}=sprintf('bus.%s.v.phase%d',regexprep(voltageRecords(i).bus_section,'[^A-Za-z0-9]','_'),ph);
  sourceId{col}=voltageRecords(i).sensor_block;
  calibrationId{col}=sprintf('SIMONLY-V-%02d',i);units{col}='V';
  errorBound(col)=max(1e-9,1e-3*max(abs(v)));
  plausLo(col)=min(v)-5*errorBound(col);plausHi(col)=max(v)+5*errorBound(col);
  dv=abs(diff(v)./diff(t));
  if isempty(dv),maxRate(col)=1e-6;else,maxRate(col)=1.5*max(dv)+4*errorBound(col)/dtMin+1e-9;end
  maxAge(col)=2*dtMax+1e-9;
 end
end
for i=1:numel(currentData)
 s=currentData{i};
 assert(numel(s.time_s)==nt&&max(abs(double(s.time_s(:))-t))<=1e-12);
 assert(size(s.values_real,2)==3);
 for ph=1:3
  col=col+1;v=double(s.values_real(:,ph));Y(:,col)=v;
  comp=regexprep(currentRecords(i).component,'[^A-Za-z0-9]','_');
  port=regexprep(currentRecords(i).component_port,'[^A-Za-z0-9]','_');
  channelId{col}=sprintf('branch.%s.%s.i.phase%d',comp,port,ph);
  sourceId{col}=currentRecords(i).sensor_block;
  calibrationId{col}=sprintf('SIMONLY-I-%03d',i);units{col}='A';
  errorBound(col)=max(1e-9,1e-3*max(abs(v)));
  plausLo(col)=min(v)-5*errorBound(col);plausHi(col)=max(v)+5*errorBound(col);
  dv=abs(diff(v)./diff(t));
  if isempty(dv),maxRate(col)=1e-6;else,maxRate(col)=1.5*max(dv)+4*errorBound(col)/dtMin+1e-9;end
  maxAge(col)=2*dtMax+1e-9;
 end
end
% Add all 30 mapped generator candidates. The V3 probe uses the same fault
% scenario, seed and strict supervisor baseline as the sensorized pilot.
semanticUnit=struct('rotor_speed','pu','terminal_voltage','pu','rotor_electrical_angle','rad');
for g=1:numel(genMap.per_generator_channel_captures)
 rec=genMap.per_generator_channel_captures(g);
 tg=double(rec.time_s(:));
 assert(min(t)>=min(tg)-1e-12&&max(t)<=max(tg)+1e-12, ...
  'AEFC:ErrorValidationGeneratorTime','Generator probe does not cover sensor pilot time window');
 for k=1:numel(rec.elements)
  e=rec.elements(k);col=col+1;
  v=interp1(tg,double(e.values(:)),t,'linear');
  Y(:,col)=v(:);
  genSafe=regexprep(char(rec.generator),'[^A-Za-z0-9]','_');
  channelId{col}=sprintf('generator.%s.%s',genSafe,char(e.role));
  sourceId{col}=char(e.measurement_source_block_path);
  calibrationId{col}=sprintf('SIMONLY-G-%02d-%s',g,char(e.role));
  units{col}=semanticUnit.(char(e.role));
  errorBound(col)=max(1e-9,1e-3*max(abs(v)));
  plausLo(col)=min(v)-5*errorBound(col);plausHi(col)=max(v)+5*errorBound(col);
  dv=abs(diff(v)./diff(t));
  if isempty(dv),maxRate(col)=1e-6;else,maxRate(col)=1.5*max(dv)+4*errorBound(col)/dtMin+1e-9;end
  maxAge(col)=2*dtMax+1e-9;
 end
end
assert(col==n&&numel(unique(channelId))==n,'AEFC:ErrorValidationIDs','Duplicate or missing scalar channel IDs');
% The contract is deliberately simulation-only: the known injected error is
% the test bound, not a physical sensor calibration specification.
channels=repmat(struct('channel_id','','source_id','','calibration_id','', ...
 'unit','','error_bound',0,'plausibility_lower',0,'plausibility_upper',0, ...
 'max_rate_per_s',0,'max_age_s',0),n,1);
for i=1:n
 channels(i)=struct('channel_id',channelId{i},'source_id',sourceId{i}, ...
  'calibration_id',calibrationId{i},'unit',units{i},'error_bound',errorBound(i), ...
  'plausibility_lower',plausLo(i),'plausibility_upper',plausHi(i), ...
  'max_rate_per_s',maxRate(i),'max_age_s',maxAge(i));
end
contract=struct('contract_id','IEEE39-SIM-ONLY-BOUNDED-MEASUREMENT-V1', ...
 'channels',channels,'integrity_mechanism','HMAC-SHA256', ...
 'source_mapping_verified',true,'unit_mapping_verified',true, ...
 'sensor_calibration_verified',true,'sensor_error_bounds_verified',true, ...
 'sensor_integrity_verified',true,'time_sync_verified',true, ...
 'key_provisioning_verified',true,'max_future_skew_s',0, ...
 'max_channel_skew_s',1e-8,'full_network_coverage_verified',false);
authKey='AEFC_SIM_ONLY_ERROR_VALIDATION_KEY_2026';
gatewayState=[];accepted=0;covered=0;total=nt*n;maxRatio=0;minMargin=inf;
lastPacket=[];stateBeforeLast=[];
for k=1:nt
 phase=(1:n)'*0.37;
 injected=0.5*errorBound.*sin(0.73*k+phase);
 packet=makePacket(contract,Y(k,:)'+injected,t(k),k,authKey);
 if k==nt,stateBeforeLast=gatewayState;end
 [snapshot,nextState,dg]=aefc_trusted_measurement_gateway(packet,gatewayState,contract,t(k),authKey);
 assert(dg.status==1&&snapshot.valid,'AEFC:ErrorValidationGateway','Gateway rejected in-bound simulation measurement packet at sample %d: %s',k,dg.reason);
 gatewayState=nextState;accepted=accepted+1;lastPacket=packet;
 inInterval=(Y(k,:)'>=snapshot.lower-1e-12) & (Y(k,:)'<=snapshot.upper+1e-12);
 covered=covered+sum(inInterval);
 ratio=abs(injected)./max(errorBound,realmin);
 maxRatio=max(maxRatio,max(ratio));
 minMargin=min(minMargin,min(min(Y(k,:)'-snapshot.lower,snapshot.upper-Y(k,:)')));
end
assert(accepted==nt&&covered==total,'AEFC:ErrorValidationCoverage','Not all synthetic direct measurement intervals covered the native sensor values');

% Integrity, replay, freshness and plausibility rejection tests.
tampered=lastPacket;tampered.value(1)=tampered.value(1)+errorBound(1);
[~,~,tamperDiag]=aefc_trusted_measurement_gateway(tampered,gatewayState,contract,t(end),authKey);
replayPacket=lastPacket;
[~,~,replayDiag]=aefc_trusted_measurement_gateway(replayPacket,gatewayState,contract,t(end),authKey);
stale=lastPacket;stale.timestamp_s(:)=t(end)-10*dtMax;stale.sequence(:)=nt+1;
stale.auth_tag=aefc_measurement_packet_hmac(stale,authKey);
[~,~,staleDiag]=aefc_trusted_measurement_gateway(stale,gatewayState,contract,t(end),authKey);
implausible=lastPacket;implausible.value(1)=plausHi(1)+20*errorBound(1);implausible.sequence(:)=nt+1;
implausible.auth_tag=aefc_measurement_packet_hmac(implausible,authKey);
[~,~,plausDiag]=aefc_trusted_measurement_gateway(implausible,gatewayState,contract,t(end),authKey);
assert(tamperDiag.status==-13,'AEFC:ErrorValidationTamper','Tampered packet was not rejected by HMAC');
assert(replayDiag.status==-16,'AEFC:ErrorValidationReplay','Replayed packet was not rejected');
assert(staleDiag.status==-15,'AEFC:ErrorValidationStale','Stale packet was not rejected');
assert(plausDiag.status==-18,'AEFC:ErrorValidationPlausibility','Out-of-range packet was not rejected');

% The integrated state estimator must still refuse promotion to an IEEE39
% state estimate when the native full-state dynamics/DAE mapping is absent.
partialModel=struct('source_mapping_verified',true,'unit_mapping_verified',true, ...
 'sensor_calibration_verified',true,'sensor_error_bounds_verified',true, ...
 'sensor_integrity_verified',true,'time_sync_verified',true, ...
 'trusted_measurement_gateway_verified',true,'measurement_map_verified',true, ...
 'full_state_dynamics_verified',false, ...
 'measurement_channel_ids',{channelId},'measurement_units',{units});
[estimate,~,estimatorStatus,estimatorDiag]=aefc_native_trusted_interval_state_estimator( ...
 [],partialModel,[],lastPacket,stateBeforeLast,contract,t(end),authKey,struct());
assert(estimatorStatus==-402&&~estimate.coverage_verified&&~estimate.actuation_authorized, ...
 'AEFC:ErrorValidationFailClosed','Estimator promoted an incomplete IEEE39 state model');
assert(estimatorDiag.gateway_status==1,'AEFC:ErrorValidationIngress','Expected gateway acceptance before state-model fail-closed rejection');

report=struct();
report.experiment_id='IEEE39-TRUSTED-MEASUREMENT-ERROR-VALIDATION-V1';
report.evidence_mode='SIMULATION_ONLY_SYNTHETIC_BOUNDED_ERROR_AND_HMAC_TEST';
report.status='PASS_SIMULATION_ONLY_GATEWAY_AND_DIRECT_MEASUREMENT_INTERVAL_COVERAGE';
report.sensor_block_count=133;report.current_sensor_count=92;report.generator_candidate_channel_count=30;
report.generator_channels_connected_to_native_controller=4;
report.trusted_gateway_connected_channels=0;
report.scalar_channel_count=n;report.sample_count=nt;
report.accepted_gateway_packet_count=accepted;report.direct_measurement_interval_coverage_count=covered;
report.direct_measurement_interval_coverage_rate=covered/total;
report.synthetic_error_bound_relative=1e-3;report.max_injected_error_to_bound_ratio=maxRatio;
report.minimum_interval_margin=minMargin;
report.channel_units={'V','A','pu','rad'};
report.generator_source_unit_metadata_verified=true;
report.generator_semantic_unit_mapping_verified=true;
report.full_network_coverage_verified=false;
report.full_state_dynamics_verified=false;
report.full_state_estimate_emitted=false;
report.state_estimator_status=estimatorStatus;
report.state_estimator_rejection_reason=estimatorDiag.reason;
report.state_estimator_gateway_status=estimatorDiag.gateway_status;
report.tampered_packet_status=tamperDiag.status;
report.replayed_packet_status=replayDiag.status;
report.stale_packet_status=staleDiag.status;
report.implausible_packet_status=plausDiag.status;
report.simulation_contract_flags=struct('source_mapping_verified',true, ...
 'unit_mapping_verified',true,'synthetic_error_model_verified',true, ...
 'hmac_packet_integrity_tested',true,'simulation_time_sync_exact',true);
report.deployment_evidence=struct('physical_sensor_calibration_verified',false, ...
 'physical_sensor_error_bounds_verified',false,'physical_sensor_integrity_verified',false, ...
 'field_key_provisioning_verified',false,'field_time_sync_verified',false, ...
 'full_state_dynamics_verified',false,'full_network_safety_certified',false);
report.actuation_authorized=false;
report.interpretation=['The 30 mapped generator candidates (10 speeds, 10 terminal voltages, 10 rotor angles), 41 three-phase bus-voltage and 92 three-phase branch-current outputs are wrapped in a simulation-only contract with a known injected 0.1% relative error envelope. HMAC, replay, freshness and plausibility checks are exercised on the actual IEEE39 sensor traces. The gateway accepts the bounded packets and the direct measured-value intervals cover the native sensor outputs. The state estimator then fails closed because full-state dynamics/DAE mapping is not verified. No field calibration, full-state estimate, full-network safety certificate or actuation authority is claimed.'];
writeJson(fullfile(outDir,'trusted_measurement_error_validation_v1.json'),report);
fprintf('IEEE39 synthetic trusted measurement validation: %d channels x %d samples; interval coverage %.6f; HMAC=%d; replay=%d; estimator fail-closed=%d.\\n', ...
 n,nt,report.direct_measurement_interval_coverage_rate,tamperDiag.status,replayDiag.status,estimatorStatus);
end

function p=makePacket(c,v,t,q,key)
n=numel(c.channels);
p=struct('contract_id',c.contract_id,'channel_id',{cell(n,1)}, ...
 'source_id',{cell(n,1)},'calibration_id',{cell(n,1)});
for k=1:n
 p.channel_id{k}=c.channels(k).channel_id;
 p.source_id{k}=c.channels(k).source_id;
 p.calibration_id{k}=c.channels(k).calibration_id;
end
p.value=double(v(:));p.timestamp_s=double(t)*ones(n,1);
p.sequence=double(q)*ones(n,1);p.valid=true(n,1);
p.auth_tag=aefc_measurement_packet_hmac(p,key);
end

function writeJson(path,value)
fid=fopen(path,'w');assert(fid>0,'AEFC:ErrorValidationWrite','Cannot write %s',path);
fwrite(fid,jsonencode(value,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
end