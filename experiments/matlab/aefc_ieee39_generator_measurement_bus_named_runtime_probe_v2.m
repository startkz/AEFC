function aefc_ieee39_generator_measurement_bus_named_runtime_probe_v2
% Non-invasive runtime capture of the 30 generator measurement channels.
% Each Bus Creator input line is tapped independently through a temporary
% To Workspace sink. Original labels, bus objects, plant and controller
% wiring are not modified.
repo=pwd;resDir=fullfile(repo,'results','ieee39_r2024b');
outDir=fullfile(repo,'results','ieee39_safety_mapping');
if ~exist(outDir,'dir'),mkdir(outDir);end
aefc_ieee39_build_stress;
model='IEEE39BusSystem_AEFCStress';
load_system(fullfile(resDir,[model '.slx']));
roleNames={'rotor_speed','terminal_voltage','rotor_electrical_angle'};
roleSourceTerms={'Rotor velocity','Terminal voltage','Rotor electrical angle'};
generatorNames={'mGen1@Bus39','mGen2@Bus31','mGen3@Bus32','mGen4@Bus33', ...
 'mGen5@Bus34','mGen6@Bus35','mGen7@Bus36','mGen8@Bus37','mGen9@Bus38','mGen10@Bus30'};
generatorPaths={'Gen1@Bus39','Gen2@Bus31','Gen3@Bus32','Gen4@Bus33','Gen5@Bus34', ...
 'Gen6@Bus35','Gen7@Bus36','Gen8@Bus37','Gen9@Bus38','Gen10@Bus30'};
varNames=cell(10,3);provenance=cell(10,1);busPaths=cell(10,1);
for g=1:10
 genPath=[model '/Generators/' generatorPaths{g}];
 bc=[genPath '/Bus Creator'];
 busPaths{g}=bc;
 bcPH=get_param(bc,'PortHandles');
 assert(numel(bcPH.Inport)==3,'AEFC:NamedBusInputCount', ...
  'Each generator Bus Creator must have three inputs: %s',bc);
 inputRecords=repmat(struct('role','','input_index',0,'line_name','', ...
  'source_block_path','','source_port','','expected_source_term',''),3,1);
 for k=1:3
  lineH=get_param(bcPH.Inport(k),'Line');
  assert(lineH>0,'AEFC:NamedBusInputLine','Missing source line for %s input %d',bc,k);
  srcBlockHandle=get_param(lineH,'SrcBlockHandle');
  srcPath='';srcBlockName='';srcPortNumber='';lineName='';
  try,srcPath=getfullname(srcBlockHandle);catch,end
  try,srcBlockName=safeText(get_param(lineH,'SrcBlock'));catch,end
  try,srcPortNumber=safeText(get_param(lineH,'SrcPort'));catch,end
  try,lineName=safeText(get_param(lineH,'Name'));catch,end
  prefix=[genPath '/'];
  if startsWith(srcBlockName,prefix),srcBlockName=srcBlockName(numel(prefix)+1:end);end
  assert(~isempty(srcBlockName)&&~isempty(srcPortNumber),'AEFC:NamedBusSourceEndpoint', ...
   'Cannot resolve source endpoint for %s input %d',bc,k);
  sinkName=sprintf('AEFC_GENBUS_NAMED_%02d_CH%02d',g,k);
  sinkPath=[genPath '/' sinkName];
  if getSimulinkBlockHandle(sinkPath)>0,delete_block(sinkPath);end
  y0=100+55*(k-1);
  add_block('simulink/Sinks/To Workspace',sinkPath, ...
   'VariableName',sinkName,'SaveFormat','Timeseries', ...
   'MaxDataPoints','inf','Decimation','1', ...
   'Position',[1180 y0 1350 y0+30]);
  sinkPH=get_param(sinkPath,'PortHandles');
  assert(numel(sinkPH.Inport)==1,'AEFC:NamedBusSinkPort','Unexpected sink port count');
  % Branch from the existing source port; do not rename the Bus Creator input.
  add_line(genPath,[srcBlockName '/' srcPortNumber],[sinkName '/1'],'autorouting','on');
  inputRecords(k)=struct('role',roleNames{k},'input_index',k, ...
   'line_name',lineName,'source_block_path',srcPath,'source_port',srcPortNumber, ...
   'expected_source_term',roleSourceTerms{k});
  varNames{g,k}=sinkName;
 end
 provenance{g}=inputRecords;
end

% Capture the original 30-channel top-level Generators output independently.
fullSink=[model '/AEFC_GEN_MEAS_BUS_NAMED_FULL'];
if getSimulinkBlockHandle(fullSink)>0,delete_block(fullSink);end
add_block('simulink/Sinks/To Workspace',fullSink, ...
 'VariableName','AEFC_GEN_MEAS_BUS_NAMED_FULL', ...
 'SaveFormat','Structure With Time','MaxDataPoints','inf','Decimation','1', ...
 'Position',[950 120 1150 160]);
add_line(model,'Generators/1','AEFC_GEN_MEAS_BUS_NAMED_FULL/1','autorouting','on');

in=Simulink.SimulationInput(model);
in=in.setModelParameter('StopTime','0.10','ReturnWorkspaceOutputs','on');
out=sim(in);
fullBus=out.get('AEFC_GEN_MEAS_BUS_NAMED_FULL');
[fullValues,fullTime]=extractStructWithTime(fullBus);
assert(~isempty(fullValues)&&numel(fullTime)>=2,'AEFC:NamedBusFullCapture', ...
 'The full generator measurement bus was not captured');

records=cell(10,1);expected=[];expectedNames={};expectedUnits={};
expectedRoles={};expectedSourcePaths={};expectedSourcePorts={};expectedTime=[];
channelMap=repmat(struct('channel_index',0,'generator','','role','', ...
 'source_signal_label','','unit','','source_block_path','','source_port',''),30,1);
sourceRoleOrderVerified=true;idx=0;
for g=1:10
 rec=struct('generator',generatorNames{g},'channel_count',3,'capture_type','individual_source_line_timeseries', ...
  'time_s',[],'elements',struct('role',{},'name',{},'unit',{},'class',{}, ...
  'dimensions',{},'values',{},'source_block_path',{},'source_port',{}));
 for k=1:3
  raw=out.get(varNames{g,k});
  [data,t,unit,err]=extractSignal(raw);
  assert(isempty(err),'AEFC:NamedBusSignalCapture','Capture error for %s: %s',varNames{g,k},err);
  data=double(data(:));t=double(t(:));
  assert(numel(data)==numel(t)&&numel(t)>=2,'AEFC:NamedBusSignalShape', ...
   'Expected one scalar timeseries for %s',varNames{g,k});
  if isempty(rec.time_s),rec.time_s=t;else
   assert(numel(t)==numel(rec.time_s)&&max(abs(t-rec.time_s))<=1e-12, ...
    'AEFC:NamedBusTime','Per-channel timestamp mismatch for %s',varNames{g,k});
  end
  p=provenance{g}(k);
  if ~contains(lower(p.source_block_path),lower(p.expected_source_term))
   sourceRoleOrderVerified=false;
  end
  rec.elements(k)=struct('role',roleNames{k},'name',p.line_name,'unit',unit, ...
   'class',class(raw),'dimensions',size(data),'values',data, ...
   'source_block_path',p.source_block_path,'source_port',p.source_port);
  if isempty(expected),expected=data;else,expected(:,end+1)=data;end %#ok<AGROW>
  expectedNames{end+1}=[generatorNames{g} '.' p.line_name]; %#ok<AGROW>
  expectedUnits{end+1}=unit;expectedRoles{end+1}=roleNames{k}; %#ok<AGROW>
  expectedSourcePaths{end+1}=p.source_block_path;expectedSourcePorts{end+1}=p.source_port; %#ok<AGROW>
  idx=idx+1;
  channelMap(idx)=struct('channel_index',idx,'generator',generatorNames{g}, ...
   'role',roleNames{k},'source_signal_label',p.line_name,'unit',unit, ...
   'source_block_path',p.source_block_path,'source_port',p.source_port);
 end
 records{g}=rec;
 if isempty(expectedTime),expectedTime=rec.time_s;end
 assert(numel(rec.time_s)==numel(expectedTime)&& ...
  max(abs(double(rec.time_s(:))-double(expectedTime(:))))<=1e-12, ...
  'AEFC:NamedBusTime','Per-generator timestamp mismatch for %s',generatorNames{g});
end

maxAbs=NaN;maxRel=NaN;flattenedVerified=false;
if isequal(size(expected),size(fullValues)) && ...
   numel(expectedTime)==numel(fullTime) && ...
   max(abs(double(expectedTime(:))-double(fullTime(:))))<=1e-12
 diff=abs(double(expected)-double(fullValues));
 maxAbs=max(diff(:));
 maxRel=max(diff(:))/max(max(abs(double(fullValues(:)))),1e-12);
 flattenedVerified=maxRel<=1e-12;
end
lineLabelsPresent=all(arrayfun(@(k)~isempty(channelMap(k).source_signal_label),1:30));
unitsPresent=all(arrayfun(@(k)~isempty(channelMap(k).unit),1:30));
info=struct();
info.model=model;info.release='MATLAB R2024b';info.stop_time_s=0.10;
info.capture_type='individual source-line Timeseries taps at each Bus Creator input';
info.runtime_samples=numel(fullTime);
if numel(fullTime)>=2,info.runtime_sample_period_s=double(fullTime(2)-fullTime(1));else,info.runtime_sample_period_s=NaN;end
info.full_generator_bus_dimension=size(fullValues,2);
info.full_generator_bus_time_s=[fullTime(1),fullTime(end)];
info.per_generator_channel_captures=records;
info.per_generator_bus_creator_paths=busPaths;
info.per_generator_bus_input_provenance=provenance;
info.channel_map=channelMap;
info.expected_flattened_channel_names=expectedNames;
info.expected_flattened_channel_units=expectedUnits;
info.expected_flattened_channel_roles=expectedRoles;
info.expected_flattened_source_block_paths=expectedSourcePaths;
info.expected_flattened_source_ports=expectedSourcePorts;
info.source_role_order_verified=sourceRoleOrderVerified;
info.flattened_vector_order_verified=flattenedVerified;
info.flattened_vector_order_max_abs_error=maxAbs;
info.flattened_vector_order_max_relative_error=maxRel;
info.source_signal_labels_present=lineLabelsPresent;
info.unit_metadata_complete=unitsPresent;
info.original_bus_creator_signal_labels_modified=false;
info.original_measurement_bus_fields_modified=false;
info.controller_wiring_modified=false;
info.measurements_sink_fields={'mGenX.w','mGenX.Vt'};
info.measurements_sink_selects_rotor_angle=false;
info.generator_bus_routed_to_AEFCNativeController=false;
info.controller_physical_measurement_channels=4;
info.sensor_integrity_verified=false;
info.sensor_error_bounds_verified=false;
info.full_network_safety_certified=false;
info.interpretation=['This non-invasive probe taps each existing Bus Creator input line separately, then compares ' ...
 'the per-generator ordered 30 scalar traces against the original top-level Generators bus. Source roles are ' ...
 'checked against source block paths. Original signal labels, Bus objects, plant wiring and controller wiring ' ...
 'are not modified. Empty line labels or units remain explicit unresolved metadata.'];
fp=fullfile(outDir,'native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json');
fid=fopen(fp,'w');assert(fid>0,'AEFC:GenBusNamedProbeIO','Cannot write named bus probe');
fwrite(fid,jsonencode(info,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
fprintf('Non-invasive generator measurement probe: %d channels; source-role order=%d; flatten order=%d; max rel error=%g.\n', ...
 info.full_generator_bus_dimension,sourceRoleOrderVerified,flattenedVerified,maxRel);
try,close_system(model,0);catch,end
end

function p=generatorPath(model,g)
names={'Gen1@Bus39','Gen2@Bus31','Gen3@Bus32','Gen4@Bus33','Gen5@Bus34', ...
       'Gen6@Bus35','Gen7@Bus36','Gen8@Bus37','Gen9@Bus38','Gen10@Bus30'};
p=[model '/Generators/' names{g}];
end
function [data,t,unit,err]=extractSignal(v)
data=[];t=[];unit='';err='';
try
 if isa(v,'Simulink.SimulationData.Signal')
  v=v.Values;
 end
 if isa(v,'timeseries')
  data=double(v.Data);t=double(v.Time(:));
  try,unit=safeText(v.DataInfo.Units);catch,end
 elseif isstruct(v)&&isfield(v,'time')&&isfield(v,'signals')
  t=double(v.time(:));data=double(v.signals.values);
  try,unit=safeText(v.signals.label);catch,end
 elseif isnumeric(v)
  data=double(v);
 else
  err=['unsupported values class: ' class(v)];
 end
catch ME,err=ME.message;end
end
function [v,t]=extractStructWithTime(s)
v=[];t=[];
if isstruct(s)&&isfield(s,'time')&&isfield(s,'signals')&&isfield(s.signals,'values')
 t=double(s.time(:));v=double(s.signals.values);
 if size(v,1)~=numel(t)&&size(v,2)==numel(t),v=v.';end
end
end
function x=safeText(v)
if ischar(v),x=v;elseif isstring(v),x=char(v);elseif isnumeric(v),x=mat2str(v);else,try,x=char(v);catch,x='';end,end
end