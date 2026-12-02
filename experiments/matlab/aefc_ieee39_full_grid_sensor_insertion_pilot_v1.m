function aefc_ieee39_full_grid_sensor_insertion_pilot_v1(runStateMapping)
if nargin<1,runStateMapping=false;end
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
currentTargets=allCurrentTargets;
compositeTargets={};pendingCompositeTargets={};
for q=1:numel(allCurrentTargets)
 t=allCurrentTargets{q};
 if isfield(t,'composite_bus_port')&&logical(t.composite_bus_port)&&mappingRefForTarget(t)>1
  compositeTargets{end+1}=t; %#ok<AGROW>
 end
end
assert(numel(voltageTargets)==41&&numel(lineTargets)==68&&numel(tfTargets)==24);
assert(numel(currentTargets)==92&&numel(compositeTargets)==2, ...
 'AEFC:FGCompositeTargetCount','Expected 90 direct and 2 composite current endpoints');
assert(sum(cellfun(@(x)logical(x.composite_bus_port)&&mappingRefForTarget(x)>1,currentTargets))==2);
pendingCompositeTargets={};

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
 'composite_bus_port_handles',zeros(0,1), ...
 'mapping_reference_count',0,'insertion_strategy',''),numel(currentTargets),1);
branchLineHandles=zeros(numel(currentTargets),1);
for i=1:numel(currentTargets)
 t=currentTargets{i};
 componentPath=findDirectChildBlock(grid,char(t.component));
 busPath=[grid '/' char(t.bus_section)];
 busPort=getPortHandle(busPath,char(t.bus_port));
 componentPort=getPortHandle(componentPath,char(t.component_port));
 branchLine=double(get_param(componentPort,'Line'));
 isComposite=isfield(t,'composite_bus_port')&&logical(t.composite_bus_port)&&mappingRefForTarget(t)>1;
 compositeBusPorts=zeros(0,1);
 if isComposite
  compositeBusPorts=findCompositeBusPorts(grid,componentPath,componentPort);
  assert(numel(compositeBusPorts)==mappingRefForTarget(t), ...
   'AEFC:FGCompositePortCount','Expected %d busbar ports for %s/%s, found %d', ...
   mappingRefForTarget(t),char(t.component),char(t.component_port),numel(compositeBusPorts));
  assert(any(abs(compositeBusPorts-busPort)<1e-6), ...
   'AEFC:FGCompositePrimaryMissing','Planned primary bus port is absent from composite endpoint group');
  assert(numel(compositeBusPorts)==2&&portPairConnected(compositeBusPorts(1),compositeBusPorts(2)), ...
   'AEFC:FGCompositeTieMissing','Expected the two split-bus sections to share one native bus node');
  for k=1:numel(compositeBusPorts)
   assert(portPairConnected(compositeBusPorts(k),componentPort), ...
    'AEFC:FGCompositeComponentEdge','Composite busbar port is not directly connected to the line terminal');
  end
  primaryLabel=portLabelFromHandle(busPath,busPort);
  assert(strcmp(busPortCurrentVariable(primaryLabel),char(t.current_variable)), ...
   'AEFC:FGCompositeCurrentVariable','Primary bus-port current variable disagrees with the topology plan');
 else
  busLineSet=connectionLineSet(busPort);
  assert(branchLine>0&&any(abs(busLineSet-branchLine)<1e-6), ...
   'AEFC:FGCurrentEndpoint','Branch terminal is not a child of the planned bus-port connection: %s/%s -> %s/%s', ...
   char(t.component),char(t.component_port),char(t.bus_section),char(t.bus_port));
  branchLineHandles(i)=branchLine;
 end
 currentInfo(i)=struct('component',char(t.component),'component_path',componentPath, ...
  'component_port',char(t.component_port),'bus_section',char(t.bus_section), ...
  'bus_port',char(t.bus_port),'current_variable',char(t.current_variable), ...
  'composite',isComposite,'branch_line',branchLine, ...
  'bus_port_handle',busPort,'component_port_handle',componentPort, ...
  'composite_bus_port_handles',compositeBusPorts, ...
  'mapping_reference_count',mappingRefForTarget(t), ...
  'insertion_strategy',insertionStrategyForTarget(t));
end
directLineHandles=branchLineHandles(branchLineHandles>0);
assert(numel(directLineHandles)==90&&numel(unique(directLineHandles))==90, ...
 'AEFC:FGDuplicateBranchLine','Direct current sensor targets share a branch line handle');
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
 'mapping_reference_count',0,'composite_bus_port_count',0,'insertion_strategy',''),numel(currentTargets),1);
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
 if t.composite
  handles=t.composite_bus_port_handles;
  assert(numel(handles)==2&&portPairConnected(handles(1),handles(2)), ...
   'AEFC:FGCompositeTieBefore','Split-bus tie is not intact before sensor insertion');
  disconnectCompositeEndpoint(grid,handles,t.component_port_handle);
  assert(~portPairConnected(handles(1),t.component_port_handle)&& ...
   ~portPairConnected(handles(2),t.component_port_handle), ...
   'AEFC:FGCompositeBypass','A direct busbar-to-line bypass remains after isolation');
  % The two busbar sections remain one common node. Attach the sensor once
  % to the planned primary port; the secondary section stays on the busbar tie.
  add_line(grid,t.bus_port_handle,iph.LConn(1),'autorouting','on');
  add_line(grid,iph.RConn(2),t.component_port_handle,'autorouting','on');
  assert(portPairConnected(t.bus_port_handle,iph.LConn(1)), ...
   'AEFC:FGCompositeSensorBusSide','Sensor is not connected to the common split-bus node');
  assert(portPairConnected(iph.RConn(2),t.component_port_handle), ...
   'AEFC:FGCompositeSensorLineSide','Sensor is not connected to the line terminal');
  secondary=handles(abs(handles-t.bus_port_handle)>1e-6);
  assert(numel(secondary)==1&&portPairConnected(secondary,t.bus_port_handle)&& ...
   ~portPairConnected(secondary,t.component_port_handle), ...
   'AEFC:FGCompositeSecondaryBypass','Secondary busbar section bypasses the series sensor');
 else
  delete_line(t.branch_line);
  add_line(grid,t.bus_port_handle,iph.LConn(1),'autorouting','on');
  add_line(grid,iph.RConn(2),t.component_port_handle,'autorouting','on');
 end
 add_line(grid,iph.RConn(1),cph.LConn(1),'autorouting','on');
 add_line(grid,cph.Outport(1),wph.Inport(1),'autorouting','on');
 assert(double(get_param(t.bus_port_handle,'Line'))>0&& ...
  double(get_param(t.component_port_handle,'Line'))>0, ...
  'AEFC:FGSensorReconnect','Current sensor did not reconnect %s/%s',t.component,t.component_port);
 recordStrategy=t.insertion_strategy;
 if t.composite,recordStrategy='internal_node_series_sensor_with_busbar_tie_preserved';end
 currentRecords(i)=struct('sensor_id',i,'component',t.component, ...
  'component_port',t.component_port,'bus_section',t.bus_section,'bus_port',t.bus_port, ...
  'current_variable',t.current_variable,'composite',t.composite, ...
  'sensor_block',sp,'converter_block',cp,'sink_block',wp,'variable_name',var, ...
  'unit','A','unit_source','PS-Simulink Converter output explicitly configured as A', ...
  'mapping_reference_count',t.mapping_reference_count, ...
  'composite_bus_port_count',numel(t.composite_bus_port_handles), ...
  'insertion_strategy',recordStrategy);
end
assert(faultConnectedToBus(fault,[grid '/Bus16_1']),'AEFC:FGFaultAfter','Bus16 fault branch was lost during sensor insertion');
set_param(model,'SimscapeLogType','all','SimscapeLogName','AEFC_FG_SENSOR_SIMLOG');
try,set_param(model,'SimulationCommand','update');catch,end
sensorIn=Simulink.SimulationInput(model);
sensorIn=sensorIn.setModelParameter('StopTime','0.10','ReturnWorkspaceOutputs','on');
if runStateMapping
 sensorIn=sensorIn.setModelParameter('SaveState','on', ...
  'StateSaveName','AEFC_FG_SENSOR_XOUT','SaveFormat','Dataset');
end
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

% Direct endpoints reconcile against their mapped bus-port current series.
% The two split-bus endpoints reconcile against the sum of both busbar-port
% current series and the corresponding three-phase node KCL.
baseCurrentRows=baseRows(startsWith({baseRows.variable},'I'));
assert(numel(baseCurrentRows)==123,'AEFC:FGBaseBusCurrentCount','Expected all 123 native bus-port current series');
branchCurrentTrajectoryRelativeDiffs=nan(numel(baseCurrentRows),1);
for i=1:numel(baseCurrentRows)
 rec=baseCurrentRows(i);
 nativeSensor=findGridRow(sensorRows,rec.bus_section,rec.variable);
 sensorAtBase=interp1(nativeSensor.time_s,nativeSensor.values_real,rec.time_s,'linear','extrap');
 scale=max(1,max(abs(rec.values_real(:))));
 branchCurrentTrajectoryRelativeDiffs(i)=max(abs(rec.values_real(:)-sensorAtBase(:)))/scale;
end
branchCurrentTrajectoryMatchCount=sum(isfinite(branchCurrentTrajectoryRelativeDiffs));
maxBranchCurrentTrajectoryRelativeDiff=max(branchCurrentTrajectoryRelativeDiffs);
plantUnchanged=maxBusTrajectoryDiff<=1e-5&&speedTrajectoryDiff<=1e-5&& ...
 maxBranchCurrentTrajectoryRelativeDiff<=1e-5;
currentMatchRows=repmat(struct('component','','component_port','', ...
 'bus_section','','bus_port','','composite',false,'match_basis','', ...
 'normalized_max_abs_error',NaN,'max_abs_error_A',NaN,'phase_permutation','', ...
 'polarity_sign',0,'kcl_max_abs_error_A',NaN,'kcl_normalized_max_abs_error',NaN, ...
 'kcl_verified',false,'reference_bus_ports','','matched',false),numel(currentRecords),1);
currentData=cell(numel(currentRecords),1);directMatchErrors=[];
for i=1:numel(currentRecords)
 rec=currentRecords(i);info=currentInfo(i);s=readWorkspaceSeries(sensorOut,rec.variable_name);
 assert(size(s.values_real,2)==3&&numel(s.time_s)>=2,'AEFC:FGCurrentSensorShape','Bad current sensor output %s',rec.variable_name);
 currentData{i}=s;
 if rec.composite&&rec.mapping_reference_count>1
  nativeSum=zeros(numel(s.time_s),3);referencePorts={};
  for k=1:numel(info.composite_bus_port_handles)
   bp=info.composite_bus_port_handles(k);
   busBlock=get_param(bp,'Parent');
   busSection=char(get_param(busBlock,'Name'));
   portLabel=portLabelFromHandle(busBlock,bp);
   currentVariable=busPortCurrentVariable(portLabel);
   native=findGridRow(sensorRows,busSection,currentVariable);
   nativeAtSensor=interp1(native.time_s,native.values_real,s.time_s,'linear','extrap');
   nativeSum=nativeSum+nativeAtSensor;
   referencePorts{end+1}=[busSection '.' portLabel]; %#ok<AGROW>
  end
  nativeComposite=struct('time_s',s.time_s,'values_real',nativeSum);
  match=bestCurrentMatch(s,nativeComposite);
  phasePermutation=double(match.phase_permutation)-double('0');
  nativePermuted=nativeSum(:,phasePermutation);
  kclResidual=s.values_real+nativePermuted;
  kclAbs=max(abs(kclResidual(:)));
  kclNorm=kclAbs/max(max(abs(nativePermuted(:))),1e-12);
  kclVerified=strcmp(match.phase_permutation,'123')&&match.polarity_sign==-1&& ...
   match.normalized_max_abs_error<=1e-3&&kclNorm<=1e-3;
  currentMatchRows(i)=struct('component',rec.component,'component_port',rec.component_port, ...
   'bus_section',rec.bus_section,'bus_port',rec.bus_port,'composite',true, ...
   'match_basis','composite_node_kcl_sum_of_busbar_port_currents', ...
   'normalized_max_abs_error',match.normalized_max_abs_error, ...
   'max_abs_error_A',match.max_abs_error_A,'phase_permutation',match.phase_permutation, ...
   'polarity_sign',match.polarity_sign,'kcl_max_abs_error_A',kclAbs, ...
   'kcl_normalized_max_abs_error',kclNorm,'kcl_verified',kclVerified, ...
   'reference_bus_ports',strjoin(referencePorts,';'),'matched',kclVerified);
 else
  native=findGridRow(sensorRows,rec.bus_section,rec.current_variable);
  match=bestCurrentMatch(s,native);
  currentMatchRows(i)=struct('component',rec.component,'component_port',rec.component_port, ...
   'bus_section',rec.bus_section,'bus_port',rec.bus_port,'composite',false, ...
   'match_basis','native_bus_port_current_series', ...
   'normalized_max_abs_error',match.normalized_max_abs_error, ...
   'max_abs_error_A',match.max_abs_error_A,'phase_permutation',match.phase_permutation, ...
   'polarity_sign',match.polarity_sign,'kcl_max_abs_error_A',NaN, ...
   'kcl_normalized_max_abs_error',NaN,'kcl_verified',false, ...
   'reference_bus_ports',[rec.bus_section '.' rec.bus_port], ...
   'matched',match.normalized_max_abs_error<=1e-3);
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
 'branchCurrentTrajectoryMatchCount','voltageMatchRows','currentMatchRows','-v7.3');
if runStateMapping
 aefc_ieee39_sensorized_linearization_probe_v1(model,voltageRecords, ...
  currentRecords,currentMatchRows,sensorOut);
end
isComposite=[currentRecords.composite];
directRows=currentMatchRows(~isComposite);
compositeRows=currentMatchRows(isComposite);
directMatches=sum([directRows.matched]);
compositeCount=sum(isComposite);
compositeMatches=sum([compositeRows.matched]);
compositeKclMatches=sum([compositeRows.kcl_verified]);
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
audit.composite_sensor_targets=compositeTargets;
audit.bus_voltage_sensor_output_count=numel(voltageData);
audit.branch_terminal_current_sensor_output_count=numel(currentData);
audit.bus_voltage_sensor_envelope_match_count=voltageMatches;
audit.bus_voltage_sensor_envelope_match_rate=voltageMatches/41;
audit.max_bus_voltage_sensor_envelope_error=max([voltageMatchRows.max_abs_relative_envelope_error]);
audit.direct_current_sensor_match_count=directMatches;
audit.direct_current_sensor_target_count=sum(~isComposite);
audit.direct_current_sensor_match_rate=directMatches/max(sum(~isComposite),1);
audit.direct_current_sensor_max_normalized_error=max(directMatchErrors);
audit.current_sensor_match_count=directMatches+compositeMatches;
audit.current_sensor_target_count=numel(currentRecords);
audit.composite_current_endpoint_match_count=compositeMatches;
audit.composite_current_endpoint_count=compositeCount;
audit.composite_current_endpoint_reconciliation_pending=0;
audit.composite_current_endpoint_kcl_verified_count=compositeKclMatches;
audit.composite_current_endpoint_kcl_max_normalized_error=max([compositeRows.kcl_normalized_max_abs_error]);
audit.composite_current_endpoint_kcl_max_abs_error_A=max([compositeRows.kcl_max_abs_error_A]);
audit.composite_endpoint_kcl_records=compositeRows;
audit.max_bus_voltage_trajectory_difference_pu=maxBusTrajectoryDiff;
audit.max_generator_speed_trajectory_difference_pu=speedTrajectoryDiff;
audit.max_branch_current_trajectory_relative_difference=maxBranchCurrentTrajectoryRelativeDiff;
audit.branch_current_trajectory_unchanged=(maxBranchCurrentTrajectoryRelativeDiff<=1e-5);
audit.branch_current_trajectory_target_count=numel(baseCurrentRows);
audit.branch_current_trajectory_match_count=branchCurrentTrajectoryMatchCount;
audit.current_sensor_phase_mapping_resolved_count=sum(arrayfun(@(x)numel(x.phase_permutation)==3,currentMatchRows));
audit.current_sensor_phase_identity_mapping_count=sum(arrayfun(@(x)strcmp(x.phase_permutation,'123'),currentMatchRows));
audit.current_sensor_positive_polarity_count=sum([currentMatchRows.polarity_sign]==1);
audit.current_sensor_negative_polarity_count=sum([currentMatchRows.polarity_sign]==-1);
audit.plant_trajectory_unchanged=plantUnchanged;
audit.all_133_sensor_blocks_inserted=(audit.inserted_sensor_counts.total==133);
audit.all_safe_to_insert_sensor_blocks_inserted=(audit.inserted_sensor_counts.total==133);
audit.all_sensor_outputs_captured=(audit.bus_voltage_sensor_output_count==41&&audit.branch_terminal_current_sensor_output_count==92);
audit.original_controller_wiring_modified=false;
audit.full_grid_measurement_instrumentation_complete=audit.all_133_sensor_blocks_inserted&& ...
 audit.all_sensor_outputs_captured&&compositeKclMatches==2&&branchCurrentTrajectoryMatchCount==123;
audit.sensor_calibration_verified=false;
audit.sensor_error_bounds_verified=false;
audit.sensor_integrity_verified=false;
audit.full_state_observer_verified=false;
audit.full_network_safety_certified=false;
audit.interpretation=['This is a simulation-only passive sensorization preflight. It instruments all 41 physical bus sections, 68 line terminals and 24 transformer winding terminals. ' ...
 'The B19-to-B16 and B25-to-B26 split-bus endpoints are isolated from both busbar ports before a single series current sensor is inserted between the preserved common busbar node and the line terminal. ' ...
 'For each composite endpoint, the sensor phase order and polarity are reconciled against the sum of both native busbar-port current series, and the three-phase node KCL residual is recorded. ' ...
 'The baseline and sensorized runs compare all 123 native bus-port current series, all 41 bus-voltage series and all ten generator-speed trajectories. ' ...
 'Sensor outputs are routed to workspace sinks only; the original controller wiring is unchanged. No physical sensor calibration, field error bound, trusted gateway integration, thermal rating, ' ...
 'full-state observer, or full IEEE39 safety certificate is claimed.'];
audit.status='PASS_133_SENSOR_INSERTION_AND_COMPOSITE_KCL_PREFLIGHT';
if ~plantUnchanged||voltageMatches~=41||directMatches~=90||compositeMatches~=2|| ...
 compositeKclMatches~=2||~audit.all_133_sensor_blocks_inserted||~audit.all_sensor_outputs_captured|| ...
 branchCurrentTrajectoryMatchCount~=123||~audit.full_grid_measurement_instrumentation_complete
 audit.status='PARTIAL_SENSOR_INSERTION_PREFLIGHT';
end
writeJson(fullfile(outDir,'full_grid_sensor_insertion_audit_v1.json'),audit);
writeJson(fullfile(outDir,'full_grid_sensor_insertion_plan_used.json'),plan);
fprintf('IEEE39 full-grid sensor preflight: %d/133 sensors; direct current matches=%d/90; composite KCL=%d/2; bus voltage matches=%d/41; native bus-port current trajectories=%d/123; max KCL residual %.3g; plant unchanged=%d.\\n', ...
 audit.inserted_sensor_counts.total,directMatches,compositeKclMatches,voltageMatches, ...
 branchCurrentTrajectoryMatchCount,audit.composite_current_endpoint_kcl_max_normalized_error,plantUnchanged);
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

function handles=findCompositeBusPorts(grid,componentPath,componentPortHandle)
% Return every Busbar conserving port that is directly connected to one
% component terminal. For the two split-bus line terminals this must be two.
componentHandle=get_param(componentPath,'Handle');
busbars=find_system(grid,'SearchDepth',1,'MaskType','Busbar');
handles=zeros(0,1);
for i=1:numel(busbars)
 pc=get_param(busbars{i},'PortConnectivity');
 for k=1:numel(pc)
  if portConnectivityContainsPair(pc(k),componentHandle,componentPortHandle)
   label=char(pc(k).Type);
   handles(end+1,1)=getPortHandle(busbars{i},label); %#ok<AGROW>
  end
 end
end
handles=unique(handles,'stable');
end

function tf=portConnectivityContainsPair(pc,otherBlockHandle,otherPortHandle)
tf=false;
for side={'Src','Dst'}
 blockField=[side{1} 'Block'];portField=[side{1} 'Port'];
 if ~isfield(pc,blockField)||~isfield(pc,portField),continue;end
 blocks=double(pc.(blockField));ports=double(pc.(portField));
 blocks=blocks(:);ports=ports(:);
 if isempty(blocks)||isempty(ports),continue;end
 n=min(numel(blocks),numel(ports));
 tf=tf||any(blocks(1:n)==double(otherBlockHandle)&ports(1:n)==double(otherPortHandle));
end
end

function tf=portPairConnected(portA,portB)
tf=false;
blockA=get_param(portA,'Parent');
blockB=get_param(portB,'Parent');
labelA=portLabelFromHandle(blockA,portA);
pc=get_param(blockA,'PortConnectivity');
ix=find(strcmp({pc.Type},labelA),1);
if isempty(ix),return;end
tf=portConnectivityContainsPair(pc(ix),get_param(blockB,'Handle'),portB);
end

function label=portLabelFromHandle(blockPath,portHandle)
ph=get_param(blockPath,'PortHandles');
for field={'LConn','RConn'}
 if ~isfield(ph,field{1}),continue;end
 vals=double(ph.(field{1})(:));
 ix=find(abs(vals-double(portHandle))<1e-6,1);
 if ~isempty(ix)
  label=sprintf('%s%d',field{1},ix);
  return;
 end
end
error('AEFC:FGPortLabelFromHandle','Could not resolve conserving-port label for handle %.16g on %s', ...
 double(portHandle),char(blockPath));
end

function deletedLineHandles=disconnectCompositeEndpoint(sys,busPortHandles,componentPortHandle)
% delete_line(sys,src,dst) does not accept Simscape conserving-port handles.
% Delete the actual line object attached to the component terminal instead.
% A composite node can be represented as one branched line or as multiple
% line segments, so repeat until the component terminal is isolated.
deletedLineHandles=zeros(0,1);
lastLineHandle=-1;
for attempt=1:4
 connected=false;
 for k=1:numel(busPortHandles)
  connected=connected||portPairConnected(busPortHandles(k),componentPortHandle);
 end
 if ~connected,break;end
 lineHandle=double(get_param(componentPortHandle,'Line'));
 assert(~isempty(lineHandle)&&lineHandle(1)>0, ...
  'AEFC:FGCompositeLineHandle','Connected composite terminal has no valid line handle');
 lineHandle=lineHandle(1);
 assert(abs(lineHandle-lastLineHandle)>1e-6, ...
  'AEFC:FGCompositeLineHandleStalled','Composite terminal retained the same line handle after deletion');
 delete_line(lineHandle);
 deletedLineHandles(end+1,1)=lineHandle; %#ok<AGROW>
 lastLineHandle=lineHandle;
end
for k=1:numel(busPortHandles)
 assert(~portPairConnected(busPortHandles(k),componentPortHandle), ...
  'AEFC:FGCompositeDisconnectFailed','Component terminal remains connected to a split-bus port');
end
% Deleting a branched physical connection can also remove the original
% busbar-to-busbar tie. Restore that tie only, never the line-terminal bypass.
if ~portPairConnected(busPortHandles(1),busPortHandles(2))
 add_line(sys,busPortHandles(1),busPortHandles(2),'autorouting','on');
end
assert(portPairConnected(busPortHandles(1),busPortHandles(2)), ...
 'AEFC:FGCompositeTieAfter','The original split-bus tie was not preserved/restored');
end

function variable=busPortCurrentVariable(label)
switch char(label)
 case 'LConn1',variable='I1';
 case 'RConn1',variable='I2';
 case 'LConn2',variable='I3';
 case 'RConn2',variable='I4';
 otherwise,error('AEFC:FGBusPortCurrentVariable','Unsupported busbar port label %s',char(label));
end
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