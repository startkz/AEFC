function aefc_ieee39_full_grid_sensor_insertion_pilot_v1
% Simulation-only full-grid sensor insertion preflight.
% Inserts 41 bus-voltage sensors and 90 safe-to-insert branch-terminal current sensors; two multi-component split-bus terminals remain deferred.
% using the topology-grounded plan. It compares sensorized and baseline
% native trajectories and reconciles direct single-component current ports.
repo=pwd;
planPath=fullfile(repo,'artifacts','full_grid_sensor_plan','results', ...
 'ieee39_safety_mapping','full_grid_sensor_insertion_plan_v1.json');
assert(exist(planPath,'file')==2,'AEFC:FGPlanMissing','Missing topology-grounded full-grid sensor plan: %s',planPath);
plan=jsondecode(fileread(planPath));
assert(strcmp(plan.status,'PASS_TOPOLOGY_GROUNDED_FULL_GRID_SENSOR_INSERTION_PLAN'));
assert(plan.sensor_target_counts.total_sensor_blocks==133);
outDir=fullfile(repo,'results','ieee39_full_grid_sensor_insertion_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
model=char(plan.model);modelPath=fullfile(repo,'results','ieee39_r2024b',[model '.slx']);
if exist(modelPath,'file')~=2,aefc_ieee39_build_stress;end
load_system(modelPath);
grid=[model '/Grid'];ctrl=[model '/AEFC_NATIVE_CONTROLLER'];
harness=[model '/AEFC_NATIVE_ATTACK_SOURCE'];
fault=[grid '/Fault (Three-Phase)'];
set_param(ctrl,'MethodCode','8','ExploratoryMode','false');
set_param(harness,'ScenarioCode','1','Seed','80','AttackScale','1','StressAmplitude','0');
try,set_param(model,'FastRestart','off');catch,end
set_param(model,'SimscapeLogType','all','SimscapeLogName','AEFC_FG_BASE_SIMLOG');
try,set_param(model,'SimulationCommand','update');catch,end
baseIn=Simulink.SimulationInput(model);
baseIn=baseIn.setModelParameter('StopTime','0.10','ReturnWorkspaceOutputs','on');
baseOut=sim(baseIn);
baseLog=getLogNode(baseOut,'AEFC_FG_BASE_SIMLOG',model);
baseRows=collectGridSimscapeRows(baseLog);
baseSpeed=readWorkspaceSeries(baseOut,'AEFC_NATIVE_GEN_ALL_10');
assert(numel(baseSpeed.time_s)>=2&&size(baseSpeed.values_real,2)==10, ...
 'AEFC:FGBaseSpeed','Baseline generator speed output must be N-by-10');

voltageTargets=plan.bus_voltage_sensor_targets;
lineTargets=plan.line_current_sensor_targets;
tfTargets=plan.transformer_current_sensor_targets;
allCurrentTargets=[num2cell(lineTargets(:));num2cell(tfTargets(:))];
currentTargets={};pendingCompositeTargets={};
for q=1:numel(allCurrentTargets)
 t=allCurrentTargets{q};
 mappingRef=1;if isfield(t,'mapping_reference_count'),mappingRef=double(t.mapping_reference_count);end
 isComposite=isfield(t,'composite_bus_port')&&logical(t.composite_bus_port);
 if isComposite&&mappingRef>1
  pendingCompositeTargets{end+1}=t; %#ok<AGROW>
 else
  currentTargets{end+1}=t; %#ok<AGROW>
 end
end
assert(numel(voltageTargets)==41&&numel(lineTargets)==68&&numel(tfTargets)==24);
assert(numel(currentTargets)==90&&numel(pendingCompositeTargets)==2);

% Preflight every physical endpoint before changing the model.
voltagePorts=cell(41,1);
for i=1:41
 t=voltageTargets(i);busPath=[grid '/' char(t.bus_section)];
 h=getPortHandle(busPath,char(t.bus_port));
 assert(double(get_param(h,'Line'))>0,'AEFC:FGVoltageEndpoint','Unconnected voltage sensor target %s/%s',busPath,char(t.bus_port));
 voltagePorts{i}=h;
end
currentInfo=repmat(struct('component','','component_path','','component_port','', ...
 'bus_section','','bus_port','','current_variable','','composite',false, ...
 'branch_line',0,'bus_port_handle',[],'component_port_handle',[], ...
 'mapping_reference_count',0,'insertion_strategy',''),numel(currentTargets),1);
branchLineHandles=zeros(numel(currentTargets),1);
for i=1:numel(currentTargets)
 t=currentTargets{i};
 componentPath=findDirectChildBlock(grid,char(t.component));
 busPath=[grid '/' char(t.bus_section)];
 busPort=getPortHandle(busPath,char(t.bus_port));
 componentPort=getPortHandle(componentPath,char(t.component_port));
 branchLine=double(get_param(componentPort,'Line'));
 busLineSet=connectionLineSet(busPort);
 assert(branchLine>0&&any(abs(busLineSet-branchLine)<1e-6), ...
  'AEFC:FGCurrentEndpoint','Branch terminal is not a child of the planned bus-port connection: %s/%s -> %s/%s', ...
  char(t.component),char(t.component_port),char(t.bus_section),char(t.bus_port));
 currentInfo(i)=struct('component',char(t.component),'component_path',componentPath, ...
  'component_port',char(t.component_port),'bus_section',char(t.bus_section), ...
  'bus_port',char(t.bus_port),'current_variable',char(t.current_variable), ...
  'composite',logical(t.composite_bus_port),'branch_line',branchLine, ...
  'bus_port_handle',busPort,'component_port_handle',componentPort, ...
  'mapping_reference_count',mappingRefForTarget(t), ...
  'insertion_strategy',insertionStrategyForTarget(t));
 branchLineHandles(i)=branchLine;
end
assert(numel(unique(branchLineHandles))==numel(currentTargets),'AEFC:FGDuplicateBranchLine','Current sensor targets share a branch line handle');
assert(faultConnectedToBus(fault,[grid '/Bus16_1']),'AEFC:FGFaultBefore','Native Bus16 fault is not connected before instrumentation');

lineVoltageLib=['ee_lib/Sensors &' newline 'Transducers/Line Voltage Sensor' newline '(Three-Phase)'];
currentSensorLib=['ee_lib/Sensors &' newline 'Transducers/Current Sensor' newline '(Three-Phase)'];
ps2slLib=['nesl_utility/PS-Simulink' newline 'Converter'];
voltageRecords=repmat(struct('sensor_id',0,'bus_section','','logical_bus','', ...
 'bus_port','','sensor_block','','converter_block','','sink_block','', ...
 'variable_name','','unit','V','unit_source','PS-Simulink Converter output explicitly configured as V'),41,1);
currentRecords=repmat(struct('sensor_id',0,'component','','component_port','', ...
 'bus_section','','bus_port','','current_variable','','composite',false, ...
 'sensor_block','','converter_block','','sink_block','','variable_name','', ...
 'unit','A','unit_source','PS-Simulink Converter output explicitly configured as A', ...
 'mapping_reference_count',0,'insertion_strategy',''),numel(currentTargets),1);
% Shunt voltage sensors are inserted first; they do not interrupt the network.
for i=1:41
 t=voltageTargets(i);safe=regexprep(char(t.bus_section),'[^A-Za-z0-9]','_');
 sid=sprintf('AEFC_FG_VS_%02d_%s',i,safe);
 cid=[sid '_PS2SL'];wid=[sid '_TOWS'];var=[sid '_DATA'];
 sp=[grid '/' sid];cp=[grid '/' cid];wp=[grid '/' wid];
 add_block(lineVoltageLib,sp,'Position',[950 60+38*i 1080 92+38*i]);
 add_block(ps2slLib,cp,'Position',[1110 60+38*i 1230 92+38*i]);
 add_block('simulink/Sinks/To Workspace',wp,'VariableName',var, ...
  'SaveFormat','Structure With Time','MaxDataPoints','inf','Decimation','1', ...
  'Position',[1260 60+38*i 1410 92+38*i]);
 set_param(cp,'Unit','V');
 vph=get_param(sp,'PortHandles');cph=get_param(cp,'PortHandles');wph=get_param(wp,'PortHandles');
 add_line(grid,voltagePorts{i},vph.LConn(1),'autorouting','on');
 add_line(grid,vph.RConn(1),cph.LConn(1),'autorouting','on');
 add_line(grid,cph.Outport(1),wph.Inport(1),'autorouting','on');
 voltageRecords(i)=struct('sensor_id',i,'bus_section',char(t.bus_section), ...
  'logical_bus',char(t.logical_bus),'bus_port',char(t.bus_port), ...
  'sensor_block',sp,'converter_block',cp,'sink_block',wp,'variable_name',var, ...
  'unit','V','unit_source','PS-Simulink Converter output explicitly configured as V');
end
% Series current sensors are inserted at the component terminal, isolating
% only that terminal edge even when the busbar port is a composite node.
for i=1:numel(currentInfo)
 t=currentInfo(i);safe=regexprep(t.component,'[^A-Za-z0-9]','_');
 portSafe=regexprep(t.component_port,'[^A-Za-z0-9]','_');
 sid=sprintf('AEFC_FG_IS_%03d_%s_%s',i,safe,portSafe);
 cid=[sid '_PS2SL'];wid=[sid '_TOWS'];var=[sid '_DATA'];
 sp=[grid '/' sid];cp=[grid '/' cid];wp=[grid '/' wid];
 y=60+28*i;
 add_block(currentSensorLib,sp,'Position',[1500 y 1620 y+34]);
 add_block(ps2slLib,cp,'Position',[1650 y 1770 y+34]);
 add_block('simulink/Sinks/To Workspace',wp,'VariableName',var, ...
  'SaveFormat','Structure With Time','MaxDataPoints','inf','Decimation','1', ...
  'Position',[1800 y 1950 y+34]);
 set_param(cp,'Unit','A');
 iph=get_param(sp,'PortHandles');cph=get_param(cp,'PortHandles');wph=get_param(wp,'PortHandles');
 assert(numel(iph.LConn)>=1&&numel(iph.RConn)>=2,'AEFC:FGSensorPorts','Unexpected current sensor conserving ports');
 delete_line(t.branch_line);
 add_line(grid,t.bus_port_handle,iph.LConn(1),'autorouting','on');
 add_line(grid,iph.RConn(2),t.component_port_handle,'autorouting','on');
 add_line(grid,iph.RConn(1),cph.LConn(1),'autorouting','on');
 add_line(grid,cph.Outport(1),wph.Inport(1),'autorouting','on');
 assert(double(get_param(t.bus_port_handle,'Line'))>0&& ...
  double(get_param(t.component_port_handle,'Line'))>0, ...
  'AEFC:FGSensorReconnect','Current sensor did not reconnect %s/%s',t.component,t.component_port);
 currentRecords(i)=struct('sensor_id',i,'component',t.component, ...
  'component_port',t.component_port,'bus_section',t.bus_section,'bus_port',t.bus_port, ...
  'current_variable',t.current_variable,'composite',t.composite, ...
  'sensor_block',sp,'converter_block',cp,'sink_block',wp,'variable_name',var, ...
  'unit','A','unit_source','PS-Simulink Converter output explicitly configured as A', ...
  'mapping_reference_count',t.mapping_reference_count,'insertion_strategy',t.insertion_strategy);
end
assert(faultConnectedToBus(fault,[grid '/Bus16_1']),'AEFC:FGFaultAfter','Bus16 fault branch was lost during sensor insertion');
set_param(model,'SimscapeLogType','all','SimscapeLogName','AEFC_FG_SENSOR_SIMLOG');
try,set_param(model,'SimulationCommand','update');catch,end
sensorIn=Simulink.SimulationInput(model);
sensorIn=sensorIn.setModelParameter('StopTime','0.10','ReturnWorkspaceOutputs','on');
sensorOut=sim(sensorIn);
sensorLog=getLogNode(sensorOut,'AEFC_FG_SENSOR_SIMLOG',model);
sensorRows=collectGridSimscapeRows(sensorLog);
sensorSpeed=readWorkspaceSeries(sensorOut,'AEFC_NATIVE_GEN_ALL_10');
assert(size(sensorSpeed.values_real,2)==10);

% Compare the no-sensor and sensorized native trajectories.
busTrajectoryDiffs=nan(41,1);
for i=1:41
 section=char(voltageTargets(i).bus_section);
 a=findGridRow(baseRows,section,'Vt');b=findGridRow(sensorRows,section,'Vt');
 bAtA=interp1(b.time_s,b.values_real(:,1),a.time_s,'linear','extrap');
 busTrajectoryDiffs(i)=max(abs(a.values_real(:,1)-bAtA));
end
speedAtBase=interp1(sensorSpeed.time_s,sensorSpeed.values_real,baseSpeed.time_s,'linear','extrap');
speedTrajectoryDiff=max(abs(baseSpeed.values_real(:)-speedAtBase(:)));
maxBusTrajectoryDiff=max(busTrajectoryDiffs);

% Validate each voltage sensor against the corresponding native bus Vt envelope.
voltageMatchRows=repmat(struct('bus_section','','max_abs_relative_envelope_error',NaN, ...
 'sensor_channels',0,'native_unit','','matched',false),41,1);
voltageData=cell(41,1);
for i=1:41
 rec=voltageRecords(i);s=readWorkspaceSeries(sensorOut,rec.variable_name);
 assert(size(s.values_real,2)==3&&numel(s.time_s)>=2,'AEFC:FGVoltageSensorShape','Bad voltage sensor output %s',rec.variable_name);
 voltageData{i}=s;
 native=findGridRow(sensorRows,rec.bus_section,'Vt');
 smag=sqrt(mean(s.values_real.^2,2));nmag=abs(native.values_real(:,1));
 sn=smag/max(mean(smag),realmin);nn=nmag/max(mean(nmag),realmin);
 snAtNative=interp1(s.time_s,sn,native.time_s,'linear','extrap');
 er=max(abs(snAtNative-nn));
 voltageMatchRows(i)=struct('bus_section',rec.bus_section, ...
  'max_abs_relative_envelope_error',er,'sensor_channels',size(s.values_real,2), ...
  'native_unit',native.unit,'matched',er<=0.02);
end

% Validate inserted branch-terminal current sensors against native bus-port
% current series. The B16-B17 composite bus port has one unique component mapping
% and is reconciled separately; the two multi-component split-bus terminals are deferred.
branchCurrentTrajectoryRelativeDiffs=zeros(numel(currentInfo),1);
for i=1:numel(currentInfo)
 rec=currentInfo(i);
 nativeBase=findGridRow(baseRows,rec.bus_section,rec.current_variable);
 nativeSensor=findGridRow(sensorRows,rec.bus_section,rec.current_variable);
 sensorAtBase=interp1(nativeSensor.time_s,nativeSensor.values_real,nativeBase.time_s,'linear','extrap');
 scale=max(1,max(abs(nativeBase.values_real(:))));
 branchCurrentTrajectoryRelativeDiffs(i)=max(abs(nativeBase.values_real(:)-sensorAtBase(:)))/scale;
end
maxBranchCurrentTrajectoryRelativeDiff=max(branchCurrentTrajectoryRelativeDiffs);
plantUnchanged=maxBusTrajectoryDiff<=1e-5&&speedTrajectoryDiff<=1e-5&& ...
 maxBranchCurrentTrajectoryRelativeDiff<=1e-5;
currentMatchRows=repmat(struct('component','','component_port','', ...
 'bus_section','','bus_port','','composite',false,'match_basis','', ...
 'normalized_max_abs_error',NaN,'max_abs_error_A',NaN,'phase_permutation','', ...
 'polarity_sign',0,'matched',false),numel(currentRecords),1);
currentData=cell(numel(currentRecords),1);directMatchErrors=[];
for i=1:numel(currentRecords)
 rec=currentRecords(i);s=readWorkspaceSeries(sensorOut,rec.variable_name);
 assert(size(s.values_real,2)==3&&numel(s.time_s)>=2,'AEFC:FGCurrentSensorShape','Bad current sensor output %s',rec.variable_name);
 currentData{i}=s;
 if rec.composite&&rec.mapping_reference_count>1
  currentMatchRows(i)=struct('component',rec.component,'component_port',rec.component_port, ...
   'bus_section',rec.bus_section,'bus_port',rec.bus_port,'composite',true, ...
   'match_basis','deferred_multi_component_composite_not_inserted', ...
   'normalized_max_abs_error',NaN,'max_abs_error_A',NaN,'phase_permutation','', ...
   'polarity_sign',0,'matched',false);
 else
  native=findGridRow(sensorRows,rec.bus_section,rec.current_variable);
  match=bestCurrentMatch(s,native);
  basis='native_bus_port_current_series';
  if rec.composite,basis='native_bus_port_current_series_unique_component_mapping';end
  currentMatchRows(i)=struct('component',rec.component,'component_port',rec.component_port, ...
   'bus_section',rec.bus_section,'bus_port',rec.bus_port,'composite',rec.composite, ...
   'match_basis',basis, ...
   'normalized_max_abs_error',match.normalized_max_abs_error, ...
   'max_abs_error_A',match.max_abs_error_A,'phase_permutation',match.phase_permutation, ...
   'polarity_sign',match.polarity_sign,'matched',match.normalized_max_abs_error<=1e-3);
  directMatchErrors(end+1)=match.normalized_max_abs_error; %#ok<AGROW>
 end
end

% Write reproducible sensor traces and result tables.
tBus=voltageData{1}.time_s(:);busTable=table(tBus,'VariableNames',{'time_s'});
for i=1:41
 s=voltageData{i};assert(numel(s.time_s)==numel(tBus)&&max(abs(s.time_s(:)-tBus))<=1e-12);
 for c=1:3
  nm=matlab.lang.makeValidName(sprintf('Bus_%s_Phase%d',voltageRecords(i).bus_section,c));
  busTable.(nm)=s.values_real(:,c);
 end
end
writetable(busTable,fullfile(outDir,'bus_voltage_sensor_series.csv'));
tCur=currentData{1}.time_s(:);currentTable=table(tCur,'VariableNames',{'time_s'});
for i=1:numel(currentData)
 s=currentData{i};assert(numel(s.time_s)==numel(tCur)&&max(abs(s.time_s(:)-tCur))<=1e-12);
 for c=1:3
  nm=matlab.lang.makeValidName(sprintf('Current_%03d_%s_%s_Phase%d',i, ...
   currentRecords(i).component,currentRecords(i).component_port,c));
  currentTable.(nm)=s.values_real(:,c);
 end
end
writetable(currentTable,fullfile(outDir,'branch_terminal_current_sensor_series.csv'));
writetable(struct2table(voltageMatchRows),fullfile(outDir,'bus_voltage_sensor_reconciliation.csv'));
writetable(struct2table(currentMatchRows),fullfile(outDir,'branch_current_sensor_reconciliation.csv'));
save(fullfile(outDir,'full_grid_sensor_insertion_results.mat'), ...
 'voltageRecords','currentRecords','voltageData','currentData', ...
 'baseSpeed','sensorSpeed','busTrajectoryDiffs','speedTrajectoryDiff', ...
 'branchCurrentTrajectoryRelativeDiffs','maxBranchCurrentTrajectoryRelativeDiff', ...
 'voltageMatchRows','currentMatchRows','-v7.3');
directMatches=sum([currentMatchRows.matched]);
compositeCount=sum([currentMatchRows.composite]);
compositeMatches=sum([currentMatchRows([currentMatchRows.composite]).matched]);
isTransformer=cellfun(@(x)startsWith(normalName(x),'tf'),{currentRecords.component});
insertedLineCount=sum(~isTransformer);
insertedTransformerCount=sum(isTransformer);
voltageMatches=sum([voltageMatchRows.matched]);
audit=struct();
audit.experiment_id='IEEE39-FULL-GRID-SENSOR-INSERTION-PILOT-V1';
audit.model=model;audit.simulation_only=true;audit.stop_time_s=0.10;
audit.sensor_target_counts=plan.sensor_target_counts;
audit.planned_sensor_counts=plan.sensor_target_counts;
audit.inserted_sensor_counts=struct('bus_voltage',numel(voltageRecords), ...
 'line_terminal_current',insertedLineCount,'transformer_winding_current',insertedTransformerCount, ...
 'total',numel(voltageRecords)+numel(currentRecords));
audit.pending_special_composite_sensor_targets=pendingCompositeTargets;
audit.pending_special_composite_sensor_count=numel(pendingCompositeTargets);
audit.bus_voltage_sensor_output_count=numel(voltageData);
audit.branch_terminal_current_sensor_output_count=numel(currentData);
audit.bus_voltage_sensor_envelope_match_count=voltageMatches;
audit.bus_voltage_sensor_envelope_match_rate=voltageMatches/41;
audit.max_bus_voltage_sensor_envelope_error=max([voltageMatchRows.max_abs_relative_envelope_error]);
audit.direct_current_sensor_match_count=directMatches;
audit.direct_current_sensor_target_count=numel(currentRecords);
audit.direct_current_sensor_match_rate=directMatches/numel(currentRecords);
audit.composite_current_endpoint_match_count=compositeMatches;
audit.direct_current_sensor_max_normalized_error=max(directMatchErrors);
audit.composite_current_endpoint_count=compositeCount;
audit.composite_current_endpoint_reconciliation_pending=numel(pendingCompositeTargets);
audit.max_bus_voltage_trajectory_difference_pu=maxBusTrajectoryDiff;
audit.max_generator_speed_trajectory_difference_pu=speedTrajectoryDiff;
audit.max_branch_current_trajectory_relative_difference=maxBranchCurrentTrajectoryRelativeDiff;
audit.branch_current_trajectory_unchanged=(maxBranchCurrentTrajectoryRelativeDiff<=1e-5);
audit.current_sensor_phase_mapping_resolved_count=sum(arrayfun(@(x)numel(x.phase_permutation)==3,currentMatchRows));
audit.current_sensor_phase_identity_mapping_count=sum(arrayfun(@(x)strcmp(x.phase_permutation,'123'),currentMatchRows));
audit.current_sensor_positive_polarity_count=sum([currentMatchRows.polarity_sign]==1);
audit.current_sensor_negative_polarity_count=sum([currentMatchRows.polarity_sign]==-1);
audit.plant_trajectory_unchanged=plantUnchanged;
audit.all_133_sensor_blocks_inserted=(audit.inserted_sensor_counts.total==133);
audit.all_safe_to_insert_sensor_blocks_inserted=(audit.inserted_sensor_counts.total==131);
audit.all_sensor_outputs_captured=(audit.bus_voltage_sensor_output_count==41&&audit.branch_terminal_current_sensor_output_count==90);
audit.original_controller_wiring_modified=false;
audit.full_grid_measurement_instrumentation_complete=audit.all_133_sensor_blocks_inserted&&audit.all_sensor_outputs_captured;
audit.sensor_calibration_verified=false;
audit.sensor_error_bounds_verified=false;
audit.sensor_integrity_verified=false;
audit.full_state_observer_verified=false;
audit.full_network_safety_certified=false;
audit.interpretation=['This is a simulation-only passive sensorization preflight. It instruments all 41 physical bus sections and 90 safe-to-insert line/transformer terminals; two split-bus composite line terminals are deferred, ' ...
 'checks that the original native bus-voltage, generator-speed and 90 monitored branch-current trajectories are unchanged, records current-sensor phase permutation and polarity, and reconciles all 90 inserted current sensor endpoints against native Simscape bus-port current logs, including the B16-B17 endpoint whose composite bus port has a unique component mapping. Two multi-component split-bus line terminals are deferred for a separate internal-node instrumentation design. Sensor outputs are routed ' ...
 'to workspace sinks only; the controller wiring is unchanged. No sensor calibration, injected error bound, trusted gateway integration, thermal rating, ' ...
 'full-state observer, or full IEEE39 safety certificate is claimed.'];
audit.status='PASS_131_SAFE_SENSOR_INSERTION_AND_PLANT_NONPERTURBATION_PREFLIGHT';
if ~plantUnchanged||voltageMatches~=41||directMatches~=numel(currentRecords)||compositeMatches~=1||~audit.all_safe_to_insert_sensor_blocks_inserted||~audit.all_sensor_outputs_captured
 audit.status='PARTIAL_SENSOR_INSERTION_PREFLIGHT';
end
writeJson(fullfile(outDir,'full_grid_sensor_insertion_audit_v1.json'),audit);
writeJson(fullfile(outDir,'full_grid_sensor_insertion_plan_used.json'),plan);
fprintf('IEEE39 full-grid sensor preflight: %d/133 planned sensors; %d inserted; %d pending split-bus endpoints; %d/41 bus voltage matches; %d/90 current matches; max branch-current trajectory diff %.3g; plant unchanged=%d.\\n', ...
 audit.planned_sensor_counts.total_sensor_blocks,audit.inserted_sensor_counts.total, ...
 audit.pending_special_composite_sensor_count,voltageMatches,directMatches, ...
 maxBranchCurrentTrajectoryRelativeDiff,plantUnchanged);
try,set_param(model,'FastRestart','off');catch,end
try,close_system(model,0);catch,end
end

function n=mappingRefForTarget(t)
n=1;
if isfield(t,'mapping_reference_count'),n=double(t.mapping_reference_count);end
end
function s=insertionStrategyForTarget(t)
s='direct_component_terminal';
if isfield(t,'insertion_strategy'),s=char(t.insertion_strategy);end
end

function h=getPortHandle(blockPath,label)
tok=regexp(char(label),'^(LConn|RConn)([0-9]+)$','tokens','once');
assert(~isempty(tok),'AEFC:FGPortLabel','Unsupported port label %s',char(label));
ph=get_param(blockPath,'PortHandles');field=tok{1};idx=str2double(tok{2});
assert(isfield(ph,field)&&numel(ph.(field))>=idx,'AEFC:FGPortMissing','Port %s missing on %s',char(label),blockPath);
h=ph.(field)(idx);
end

function p=findDirectChildBlock(parent,name)
target=normalName(name);hits={};
all=find_system(parent,'SearchDepth',1,'Type','Block');
for i=1:numel(all)
 try
  if strcmp(normalName(get_param(all{i},'Name')),target),hits{end+1}=all{i};end %#ok<AGROW>
 catch
 end
end
assert(numel(hits)==1,'AEFC:FGComponentBlock','Expected one component block named %s under %s; found %d',name,parent,numel(hits));
p=hits{1};
end
function s=normalName(x),s=lower(regexprep(char(x),'[^A-Za-z0-9]',''));end

function hs=connectionLineSet(port)
root=double(get_param(port,'Line'));hs=root(:);
if isempty(root)||any(root<=0),return;end
for h=root(:)'
 try,p=double(get_param(h,'LineParent'));hs=[hs;p(:)];catch,end %#ok<AGROW>
 try,c=double(get_param(h,'LineChildren'));hs=[hs;c(:)];catch,end %#ok<AGROW>
end
hs=unique(hs(isfinite(hs)&hs>0));
end

function logNode=getLogNode(out,name,model)
logNode=[];try,logNode=out.get(name);catch,end
if ~isa(logNode,'simscape.logging.Node')
 try,logNode=simscape.logging.getSimulationLog(model);catch,end
end
assert(isa(logNode,'simscape.logging.Node'),'AEFC:FGSimscapeLog','Missing Simscape logging node %s',name);
end

function rows=collectGridSimscapeRows(logNode)
rows=struct('bus_section',{},'variable',{},'path',{},'unit',{},'time_s',{},'values_real',{});
gridNode=[];try,gridNode=logNode.Grid;catch,end
if ~isa(gridNode,'simscape.logging.Node')
 names=properties(logNode);
 for i=1:numel(names),if strcmpi(names{i},'Grid'),try,gridNode=logNode.(names{i});catch,end;break;end,end
end
assert(isa(gridNode,'simscape.logging.Node'),'AEFC:FGGridLog','No Grid node in Simscape log');
stack={gridNode};paths={'Grid'};head=1;visited=0;
while head<=numel(stack)&&visited<100000
 nd=stack{head};parent=paths{head};head=head+1;visited=visited+1;
 if numel(strsplit(parent,'/'))>24,continue;end
 names=properties(nd);
 for j=1:numel(names)
  key=names{j};child=[];try,child=nd.(key);catch,end
  if isa(child,'simscape.logging.Node')
   stack{end+1}=child;paths{end+1}=[parent '/' key]; %#ok<AGROW>
  elseif isa(child,'simscape.logging.Series')&&strcmp(key,'series')
   tok=regexp(parent,'^Grid/(Bus[0-9]+(?:_[0-9]+)?)/(Vt|I[0-9]+)$','tokens','once');
   if isempty(tok),continue;end
   try
    unit=char(child.unit);tt=double(time(child));vv=double(values(child));
    if isempty(tt)||isempty(vv),continue;end
    tt=tt(:);sz=size(vv);td=find(sz==numel(tt),1,'first');
    if ~isempty(td),order=[td,setdiff(1:ndims(vv),td,'stable')];vv=permute(vv,order);vv=reshape(vv,numel(tt),[]);
    elseif mod(numel(vv),numel(tt))==0,vv=reshape(vv,numel(tt),[]);else,continue;end
    [tt,ia]=unique(tt,'stable');vv=vv(ia,:);
    if numel(tt)<2,continue;end
    rows(end+1)=struct('bus_section',tok{1},'variable',tok{2}, ...
     'path',[parent '/' key],'unit',unit,'time_s',tt(:),'values_real',real(vv)); %#ok<AGROW>
   catch
   end
  end
 end
end
end

function row=findGridRow(rows,bus,variable)
ix=find(strcmp({rows.bus_section},char(bus))&strcmp({rows.variable},char(variable)));
assert(numel(ix)==1,'AEFC:FGNativeRow','Expected one native Simscape row for %s/%s, found %d',bus,variable,numel(ix));
row=rows(ix);
end

function s=readWorkspaceSeries(out,name)
x=out.get(name);t=[];v=[];
if isa(x,'timeseries'),t=double(x.Time(:));v=double(x.Data);
elseif isstruct(x)&&isfield(x,'time')&&isfield(x,'signals')
 t=double(x.time(:));sig=x.signals;
 if numel(sig)==1,v=double(sig.values);else
  cols=cell(1,numel(sig));for k=1:numel(sig),cols{k}=double(sig(k).values);end;v=cat(2,cols{:});
 end
else,error('AEFC:FGWorkspace','Unsupported workspace signal type %s',class(x));end
sz=size(v);td=find(sz==numel(t),1,'first');
if ~isempty(td),order=[td,setdiff(1:ndims(v),td,'stable')];v=permute(v,order);v=reshape(v,numel(t),[]);
elseif mod(numel(v),numel(t))==0,v=reshape(v,numel(t),[]);
else,error('AEFC:FGWorkspaceShape','Signal %s has inconsistent time/data dimensions',name);end
assert(size(v,1)==numel(t));
s=struct('time_s',t(:),'values_real',real(v),'values_imag',imag(v));
end

function m=bestCurrentMatch(sensor,native)
tt=sensor.time_s(:);vs=sensor.values_real;
nv=interp1(native.time_s(:),native.values_real,tt,'linear','extrap');
assert(size(vs,2)==3&&size(nv,2)==3,'AEFC:FGCurrentPhase','Current match requires three phases');
perms3=perms(1:3);best=inf;bestAbs=inf;bestPerm='123';bestSign=1;
for i=1:size(perms3,1)
 for signv=[-1,1]
  e=vs-signv*nv(:,perms3(i,:));
  den=max(max(abs(nv(:))),1e-12);
  score=max(abs(e(:)))/den;
  if score<best,best=score;bestAbs=max(abs(e(:)));bestPerm=sprintf('%d%d%d',perms3(i,:));bestSign=signv;end
 end
end
m=struct('normalized_max_abs_error',best,'max_abs_error_A',bestAbs, ...
 'phase_permutation',bestPerm,'polarity_sign',bestSign);
end

function tf=faultConnectedToBus(fault,busPath)
tf=false;
try
 pc=get_param(fault,'PortConnectivity');busHandle=get_param(busPath,'Handle');
 for k=1:numel(pc)
  hs=[pc(k).SrcBlock(:);pc(k).DstBlock(:)];
  if any(hs==busHandle),tf=true;return;end
 end
catch
end
end

function writeJson(path,value)
fid=fopen(path,'w');assert(fid>0,'AEFC:FGWrite','Cannot write %s',path);
fwrite(fid,jsonencode(value,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
end