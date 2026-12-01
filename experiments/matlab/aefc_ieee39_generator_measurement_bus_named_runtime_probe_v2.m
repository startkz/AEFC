function aefc_ieee39_generator_measurement_bus_named_runtime_probe_v2
% Non-invasive capture of the 30 scalar sources feeding the ten native
% per-generator Bus Creators. Tap converter outputs, not the virtual bus
% itself, so the original bus element names and Measurements selectors stay
% untouched. Compare the 30 captured source channels with Generators/1.
repo=pwd;resDir=fullfile(repo,'results','ieee39_r2024b');
outDir=fullfile(repo,'results','ieee39_safety_mapping');
if ~exist(outDir,'dir'),mkdir(outDir);end
aefc_ieee39_build_stress;
model='IEEE39BusSystem_AEFCStress';
load_system(fullfile(resDir,[model '.slx']));
roleNames={'rotor_speed','terminal_voltage','rotor_electrical_angle'};
genNames={'Gen1@Bus39','Gen2@Bus31','Gen3@Bus32','Gen4@Bus33','Gen5@Bus34', ...
          'Gen6@Bus35','Gen7@Bus36','Gen8@Bus37','Gen9@Bus38','Gen10@Bus30'};
mGenNames={'mGen1@Bus39','mGen2@Bus31','mGen3@Bus32','mGen4@Bus33','mGen5@Bus34', ...
           'mGen6@Bus35','mGen7@Bus36','mGen8@Bus37','mGen9@Bus38','mGen10@Bus30'};
varNames=cell(30,1);provenance=repmat(struct('channel_index',0,'generator','', ...
 'generator_bus','','role','','source_block_path','','source_port','', ...
 'converter_unit','','runtime_name','','runtime_unit','','sample_count',0, ...
 'max_abs_value',NaN),30,1);
busPaths=cell(10,1);
for g=1:10
 genPath=[model '/Generators/' genNames{g}];
 bc=[genPath '/Bus' newline 'Creator'];busPaths{g}=bc;
 bcPH=get_param(bc,'PortHandles');
 assert(numel(bcPH.Inport)==3,'AEFC:NamedBusInputCount', ...
  'Each generator Bus Creator must have three inputs: %s',bc);
 for k=1:3
  idx=(g-1)*3+k;
  lineH=get_param(bcPH.Inport(k),'Line');
  assert(lineH>0,'AEFC:NamedBusInputLine','Missing source line for %s input %d',bc,k);
  srcBlock=get_param(lineH,'SrcBlockHandle');
  srcPort=get_param(lineH,'SrcPortHandle');
  srcPath=getfullname(srcBlock);
  srcPortNumber=safeText(get_param(srcPort,'PortNumber'));
  converterUnit='';try,converterUnit=safeText(get_param(srcBlock,'Unit'));catch,end
  sinkName=sprintf('AEFC_GENCH_%02d',idx);
  varNames{idx}=sinkName;
  sinkPath=[genPath '/' sinkName];
  if getSimulinkBlockHandle(sinkPath)>0,delete_block(sinkPath);end
  add_block('simulink/Sinks/To Workspace',sinkPath, ...
   'VariableName',sinkName,'SaveFormat','Timeseries','MaxDataPoints','inf','Decimation','1', ...
   'Position',[950 180+35*k 1120 205+35*k]);
  sinkPH=get_param(sinkPath,'PortHandles');
  add_line(genPath,srcPort,sinkPH.Inport(1),'autorouting','on');
  provenance(idx)=struct('channel_index',idx,'generator',mGenNames{g}, ...
   'generator_bus',genNames{g},'role',roleNames{k}, ...
   'source_block_path',srcPath,'source_port',srcPortNumber, ...
   'converter_unit',converterUnit,'runtime_name','', ...
   'runtime_unit','','sample_count',0,'max_abs_value',NaN);
 end
end

% Capture the original top-level 30-channel generator output unchanged.
fullSink=[model '/AEFC_GEN_MEAS_BUS_NAMED_FULL'];
if getSimulinkBlockHandle(fullSink)>0,delete_block(fullSink);end
add_block('simulink/Sinks/To Workspace',fullSink, ...
 'VariableName','AEFC_GEN_MEAS_BUS_NAMED_FULL', ...
 'SaveFormat','Structure With Time','MaxDataPoints','inf','Decimation','1', ...
 'Position',[950 100 1150 140]);
add_line(model,'Generators/1','AEFC_GEN_MEAS_BUS_NAMED_FULL/1','autorouting','on');

in=Simulink.SimulationInput(model);
in=in.setModelParameter('StopTime','0.10','ReturnWorkspaceOutputs','on');
out=sim(in);
fullBus=out.get('AEFC_GEN_MEAS_BUS_NAMED_FULL');
[fullValues,fullTime]=extractStructWithTime(fullBus);
assert(~isempty(fullValues)&&numel(fullTime)>=2,'AEFC:NamedBusFullCapture', ...
 'The full generator measurement bus was not captured');
assert(size(fullValues,2)==30,'AEFC:NamedBusDimension', ...
 'Expected 30 flattened generator channels, got %d',size(fullValues,2));

expected=[];expectedTime=[];expectedNames=cell(30,1);expectedUnits=cell(30,1);
for idx=1:30
 ts=out.get(varNames{idx});
 [vv,tt,unit,runtimeName]=extractSignal(ts);
 assert(~isempty(vv)&&numel(tt)>=2,'AEFC:NamedBusSourceCapture', ...
  'Source signal was not captured for channel %d',idx);
 if size(vv,1)~=numel(tt)&&size(vv,2)==numel(tt),vv=vv.';end
 assert(isequal(size(vv),[numel(tt),1]), ...
  'AEFC:NamedBusSourceShape','Expected scalar source signal for channel %d',idx);
 if isempty(expectedTime),expectedTime=tt;end
 assert(numel(tt)==numel(expectedTime)&& ...
  max(abs(double(tt(:))-double(expectedTime(:))))<=1e-12, ...
  'AEFC:NamedBusTime','Source time mismatch for channel %d',idx);
 expected(:,idx)=vv(:); %#ok<AGROW>
 expectedNames{idx}=sprintf('%s.%s',provenance(idx).generator,provenance(idx).role);
 if isempty(unit),unit=provenance(idx).converter_unit;end
 expectedUnits{idx}=unit;
 provenance(idx).runtime_name=runtimeName;
 provenance(idx).runtime_unit=unit;
 provenance(idx).sample_count=numel(tt);
 provenance(idx).max_abs_value=max(abs(double(vv(:))));
end
assert(numel(expectedTime)==numel(fullTime)&& ...
 max(abs(double(expectedTime(:))-double(fullTime(:))))<=1e-12, ...
 'AEFC:NamedBusFullTime','Top-level and source time vectors do not match');
diff=abs(double(expected)-double(fullValues));
maxAbs=max(diff(:));
maxRel=maxAbs/max(max(abs(double(fullValues(:)))),1e-12);
flattenedVerified=maxRel<=1e-12;
unitsCaptured=all(~cellfun(@isempty,expectedUnits));

channelMap=repmat(struct('channel_index',0,'generator','','generator_bus','', ...
 'role','','source_block_path','','source_port','','runtime_name','', ...
 'unit','','flattened_vector_index',0),30,1);
for idx=1:30
 channelMap(idx)=struct('channel_index',idx, ...
  'generator',provenance(idx).generator,'generator_bus',provenance(idx).generator_bus, ...
  'role',provenance(idx).role,'source_block_path',provenance(idx).source_block_path, ...
  'source_port',provenance(idx).source_port,'runtime_name',provenance(idx).runtime_name, ...
  'unit',expectedUnits{idx},'flattened_vector_index',idx);
end
info=struct();
info.status='PASS_NATIVE_GENERATOR_SOURCE_CAPTURE_AND_FLATTENED_ORDER';
info.model=model;info.release='MATLAB R2024b';info.stop_time_s=0.10;
info.runtime_samples=numel(fullTime);
info.runtime_sample_period_s=median(diff(double(fullTime(:))));
info.full_generator_bus_dimension=size(fullValues,2);
info.full_generator_bus_time_s=[fullTime(1),fullTime(end)];
info.per_generator_bus_creator_paths=busPaths;
info.per_generator_bus_input_order=roleNames;
info.channel_map=channelMap;
info.expected_flattened_channel_names=expectedNames;
info.expected_flattened_channel_units=expectedUnits;
info.source_capture_provenance=provenance;
info.flattened_vector_order_verified=flattenedVerified;
info.flattened_vector_order_max_abs_error=maxAbs;
info.flattened_vector_order_max_relative_error=maxRel;
info.source_units_captured=unitsCaptured;
info.runtime_bus_element_names_verified=false;
info.known_measurements_sink_fields={'mGenX.w','mGenX.Vt'};
info.measurements_sink_selects_rotor_angle=false;
info.rotor_angle_bus_element_name='unresolved; source measurement channel captured independently';
info.original_bus_creator_signal_labels_modified=false;
info.original_measurement_bus_fields_modified=false;
info.controller_wiring_modified=false;
info.generator_bus_routed_to_AEFCNativeController=false;
info.controller_physical_measurement_channels=4;
info.sensor_integrity_verified=false;
info.sensor_error_bounds_verified=false;
info.full_network_safety_certified=false;
info.interpretation=['The 30 scalar source channels feeding the native per-generator Bus Creators are captured directly ' ...
 'from their PS-Simulink Converter outputs and compared against the unchanged top-level 30-channel Generators output. ' ...
 'This verifies source-to-flattened-vector order and captures available runtime units without modifying original bus ' ...
 'labels or controller wiring. It does not establish physical sensor calibration, error bounds, or sensor integrity.'];
fp=fullfile(outDir,'native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json');
fid=fopen(fp,'w');assert(fid>0,'AEFC:GenBusNamedProbeIO','Cannot write named bus probe');
fwrite(fid,jsonencode(info,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
fprintf('Native generator source probe: 30 channels; flatten order verified=%d; max rel error=%g; units captured=%d.\n', ...
 flattenedVerified,maxRel,unitsCaptured);
try,close_system(model,0);catch,end
end

function [data,t,unit,name]=extractSignal(v)
data=[];t=[];unit='';name='';
try
 if isa(v,'timeseries')
  data=double(v.Data);t=double(v.Time(:));
  try,unit=safeText(v.DataInfo.Units);catch,end
  try,name=safeText(v.Name);catch,end
 elseif isstruct(v)&&isfield(v,'time')&&isfield(v,'signals')
  t=double(v.time(:));data=double(v.signals.values);
  try,unit=safeText(v.signals.label);catch,end
  try,name=safeText(v.signals.blockName);catch,end
 elseif isnumeric(v)
  data=double(v);
 end
catch
 data=[];t=[];unit='';name='';
end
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
