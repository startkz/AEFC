function aefc_ieee39_generator_measurement_bus_named_runtime_probe_v2
% Non-invasive runtime capture of the existing per-generator measurement bus (preserve original field names).
% The original Bus Creator labels, Bus objects, plant, and controller wiring
% are preserved. Temporary Dataset sinks are attached by port handles only.
repo=pwd;resDir=fullfile(repo,'results','ieee39_r2024b');
outDir=fullfile(repo,'results','ieee39_safety_mapping');
if ~exist(outDir,'dir'),mkdir(outDir);end
aefc_ieee39_build_stress;
model='IEEE39BusSystem_AEFCStress';
load_system(fullfile(resDir,[model '.slx']));
varNames=cell(10,1);busPaths=cell(10,1);
roleNames={'rotor_speed','terminal_voltage','rotor_electrical_angle'};
provenance=cell(10,1);
for g=1:10
 genPath=generatorPath(model,g);
 bc=[genPath '/Bus' newline 'Creator'];
 busPaths{g}=bc;
 sinkName=sprintf('AEFC_GENBUS_NAMED_%02d',g);
 varNames{g}=sinkName;
 sinkPath=[genPath '/' sinkName];
 if getSimulinkBlockHandle(sinkPath)>0,delete_block(sinkPath);end
 add_block('simulink/Sinks/To Workspace',sinkPath, ...
  'VariableName',sinkName,'SaveFormat','Dataset','MaxDataPoints','inf','Decimation','1', ...
  'Position',[950 220 1120 250]);
 bcPH=get_param(bc,'PortHandles');
 sinkPH=get_param(sinkPath,'PortHandles');
 assert(numel(bcPH.Outport)==1 && numel(sinkPH.Inport)==1, ...
  'AEFC:NamedBusPorts','Unexpected Bus Creator or Dataset sink port count for %s',bc);
 add_line(genPath,bcPH.Outport(1),sinkPH.Inport(1),'autorouting','on');
 assert(numel(bcPH.Inport)==3,'AEFC:NamedBusInputCount', ...
  'Each generator bus must have three inputs');
 inputRecords=repmat(struct('role','','input_index',0,'line_name','', ...
  'source_block_path','','source_port',''),3,1);
 for k=1:3
  lineH=get_param(bcPH.Inport(k),'Line');
  assert(lineH>0,'AEFC:NamedBusInputLine','Missing source line for %s input %d',bc,k);
  srcBlock=get_param(lineH,'SrcBlockHandle');
  srcPort=get_param(lineH,'SrcPortHandle');
  srcPath='';srcPortNumber='';
  try,srcPath=getfullname(srcBlock);catch,end
  try,srcPortNumber=safeText(get_param(srcPort,'PortNumber'));catch,end
  lineName='';try,lineName=safeText(get_param(lineH,'Name'));catch,end
  inputRecords(k)=struct('role',roleNames{k},'input_index',k, ...
   'line_name',lineName,'source_block_path',srcPath,'source_port',srcPortNumber);
 end
 provenance{g}=inputRecords;
end

% Capture the existing 30-channel top-level Generators output in parallel.
fullSink=[model '/AEFC_GEN_MEAS_BUS_NAMED_FULL'];
if getSimulinkBlockHandle(fullSink)>0,delete_block(fullSink);end
add_block('simulink/Sinks/To Workspace',fullSink,'VariableName','AEFC_GEN_MEAS_BUS_NAMED_FULL', ...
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
for g=1:10
 ds=out.get(varNames{g});
 records{g}=extractDataset(ds,generatorName(g));
 rec=records{g};
 assert(rec.dataset_element_count==3 && numel(rec.elements)==3, ...
  'AEFC:NamedBusDatasetCount','Expected three Dataset elements for %s',rec.generator);
 if isempty(expectedTime),expectedTime=rec.time_s;end
 assert(numel(rec.time_s)==numel(expectedTime) && ...
  max(abs(double(rec.time_s(:))-double(expectedTime(:))))<=1e-12, ...
  'AEFC:NamedBusTime','Per-generator Dataset time mismatch for %s',rec.generator);
 for k=1:3
  e=rec.elements(k);vv=double(e.values);
  if size(vv,1)~=numel(rec.time_s)&&size(vv,2)==numel(rec.time_s),vv=vv.';end
  assert(isequal(size(vv),[numel(rec.time_s),1]), ...
   'AEFC:NamedBusElementShape','Expected one scalar time series for %s element %d',rec.generator,k);
  if isempty(expected),expected=vv;else,expected(:,end+1)=vv;end %#ok<AGROW>
  expectedNames{end+1}=[rec.generator '.' e.name]; %#ok<AGROW>
  expectedUnits{end+1}=e.unit; %#ok<AGROW>
  expectedRoles{end+1}=roleNames{k}; %#ok<AGROW>
  expectedSourcePaths{end+1}=provenance{g}(k).source_block_path; %#ok<AGROW>
  expectedSourcePorts{end+1}=provenance{g}(k).source_port; %#ok<AGROW>
 end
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

channelMap=repmat(struct('channel_index',0,'generator','','role','', ...
 'dataset_element_name','','unit','','source_block_path','','source_port',''),30,1);
idx=0;
for g=1:10
 for k=1:3
  idx=idx+1;e=records{g}.elements(k);
  channelMap(idx)=struct('channel_index',idx,'generator',records{g}.generator, ...
   'role',roleNames{k},'dataset_element_name',e.name,'unit',e.unit, ...
   'source_block_path',provenance{g}(k).source_block_path, ...
   'source_port',provenance{g}(k).source_port);
 end
end

info=struct();
info.model=model;info.release='MATLAB R2024b';info.stop_time_s=0.10;
info.runtime_samples=numel(fullTime);
info.runtime_sample_period_s=median(diff(double(fullTime(:))));
info.full_generator_bus_dimension=size(fullValues,2);
info.full_generator_bus_time_s=[fullTime(1),fullTime(end)];
info.per_generator_bus_captures=records;
info.per_generator_bus_creator_paths=busPaths;
info.per_generator_bus_input_provenance=provenance;
info.channel_map=channelMap;
info.expected_flattened_channel_names=expectedNames;
info.expected_flattened_channel_units=expectedUnits;
info.expected_flattened_channel_roles=expectedRoles;
info.expected_flattened_source_block_paths=expectedSourcePaths;
info.expected_flattened_source_ports=expectedSourcePorts;
info.flattened_vector_order_verified=flattenedVerified;
info.flattened_vector_order_max_abs_error=maxAbs;
info.flattened_vector_order_max_relative_error=maxRel;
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
info.interpretation=['This non-invasive probe records the existing per-generator bus through temporary Dataset branches ' ...
 'and compares the ordered 30 scalar channels against the original top-level Generators bus. Original signal labels, ' ...
 'Bus objects, plant wiring and AEFC controller wiring are not modified. The signals remain model-generated candidates, ' ...
 'not authenticated sensor telemetry; units and calibration require separate review.'];
fp=fullfile(outDir,'native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json');
fid=fopen(fp,'w');assert(fid>0,'AEFC:GenBusNamedProbeIO','Cannot write named bus probe');
fwrite(fid,jsonencode(info,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
fprintf('Non-invasive named bus probe: %d channels; flatten order verified=%d; max rel error=%g.\n', ...
 info.full_generator_bus_dimension,flattenedVerified,maxRel);
try,close_system(model,0);catch,end
end

function p=generatorPath(model,g)
names={'Gen1@Bus39','Gen2@Bus31','Gen3@Bus32','Gen4@Bus33','Gen5@Bus34', ...
       'Gen6@Bus35','Gen7@Bus36','Gen8@Bus37','Gen9@Bus38','Gen10@Bus30'};
p=[model '/Generators/' names{g}];
end
function n=generatorName(g)
names={'mGen1@Bus39','mGen2@Bus31','mGen3@Bus32','mGen4@Bus33','mGen5@Bus34', ...
       'mGen6@Bus35','mGen7@Bus36','mGen8@Bus37','mGen9@Bus38','mGen10@Bus30'};
n=names{g};
end
function rec=extractDataset(ds,gen)
rec=struct('generator',gen,'dataset_class',class(ds),'dataset_element_count',0, ...
 'time_s',[],'elements',struct('name',{},'unit',{},'class',{},'dimensions',{},'values',{},'error',{}));
try
 n=ds.numElements;rec.dataset_element_count=n;
 for k=1:n
  sig=ds.getElement(k);nm=safeText(sig.Name);val=sig.Values;
  [data,t,unit,err]=extractSignal(val);
  if isempty(rec.time_s)&&~isempty(t),rec.time_s=t;end
  rec.elements(end+1)=struct('name',nm,'unit',unit,'class',class(val), ...
   'dimensions',size(data),'values',data,'error',err); %#ok<AGROW>
 end
catch ME
 rec.dataset_error=ME.message;
end
end
function [data,t,unit,err]=extractSignal(v)
data=[];t=[];unit='';err='';
try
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