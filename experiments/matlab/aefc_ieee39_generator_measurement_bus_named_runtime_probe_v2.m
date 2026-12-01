function aefc_ieee39_generator_measurement_bus_named_runtime_probe_v2
% Capture each native per-generator bus as a Dataset while also capturing
% the existing 30-channel Generators output. No controller or physical
% network wiring is changed; only temporary To Workspace signal branches
% are added in memory and discarded when the model closes without saving.
repo=pwd;resDir=fullfile(repo,'results','ieee39_r2024b');
outDir=fullfile(repo,'results','ieee39_safety_mapping');
if ~exist(outDir,'dir'),mkdir(outDir);end
aefc_ieee39_build_stress;
model='IEEE39BusSystem_AEFCStress';
load_system(fullfile(resDir,[model '.slx']));
sinkNames=cell(10,1);varNames=cell(10,1);busPaths=cell(10,1);
for g=1:10
 genPath=generatorPath(model,g);
 bc=[genPath '/Bus' newline 'Creator'];
 busPaths{g}=bc;
 sinkName=sprintf('AEFC_GENBUS_NAMED_%02d',g);
 varName=sprintf('AEFC_GENBUS_NAMED_%02d',g);
 sinkNames{g}=sinkName;varNames{g}=varName;
 sinkPath=[model '/' sinkName];
 if getSimulinkBlockHandle(sinkPath)>0,delete_block(sinkPath);end
 add_block('simulink/Sinks/To Workspace',sinkPath, ...
  'VariableName',varName,'SaveFormat','Dataset','MaxDataPoints','inf','Decimation','1', ...
  'Position',[950 220+45*g 1120 250+45*g]);
 add_line(model,[relativePath(model,bc) '/1'],[sinkName '/1'],'autorouting','on');
end
% Capture the top-level 30-channel output with the same runtime interval.
fullSink=[model '/AEFC_GEN_MEAS_BUS_NAMED_FULL'];
if getSimulinkBlockHandle(fullSink)>0,delete_block(fullSink);end
add_block('simulink/Sinks/To Workspace',fullSink,'VariableName','AEFC_GEN_MEAS_BUS_NAMED_FULL', ...
 'SaveFormat','Structure With Time','MaxDataPoints','inf','Decimation','1', ...
 'Position',[950 120 1150 160]);
add_line(model,'Generators/1','AEFC_GEN_MEAS_BUS_NAMED_FULL/1','autorouting','on');

% Ask Simulink to materialize the Bus object from each actual Bus Creator.
busObjects=cell(10,1);busObjectNames=cell(10,1);busObjectErrors=cell(10,1);
for g=1:10
 try
  bi=Simulink.Bus.createObject(model,busPaths{g});
  busObjectNames{g}=bi.busName;
  bo=evalin('base',bi.busName);
  busObjects{g}=extractBusElements(bo,0);
  busObjectErrors{g}='';
 catch ME
  busObjects{g}=struct([]);
  busObjectNames{g}='';
  busObjectErrors{g}=ME.message;
 end
end

in=Simulink.SimulationInput(model);
in=in.setModelParameter('StopTime','0.10','ReturnWorkspaceOutputs','on');
out=sim(in);
fullBus=out.get('AEFC_GEN_MEAS_BUS_NAMED_FULL');
[fullValues,fullTime]=extractStructWithTime(fullBus);
records=cell(10,1);expected=[];expectedNames={};expectedUnits={};expectedTime=[];
for g=1:10
 ds=out.get(varNames{g});
 records{g}=extractDataset(ds,generatorName(g));
 if isempty(expectedTime),expectedTime=records{g}.time_s;end
 for k=1:numel(records{g}.elements)
  e=records{g}.elements(k);
  if isempty(e.values),continue;end
  vv=double(e.values);
  if size(vv,1)~=numel(records{g}.time_s)&&size(vv,2)==numel(records{g}.time_s),vv=vv.';end
  if isempty(expected),expected=vv(:);expected=reshape(vv,numel(records{g}.time_s),1);else,expected(:,end+1)=vv(:);end %#ok<AGROW>
  expectedNames{end+1}=[generatorName(g) '.' e.name]; %#ok<AGROW>
  expectedUnits{end+1}=e.unit; %#ok<AGROW>
 end
end
maxAbs=NaN;maxRel=NaN;flattenedVerified=false;
if ~isempty(expected)&&isequal(size(expected),size(fullValues))&&numel(expectedTime)==numel(fullTime)&& ...
   max(abs(double(expectedTime(:))-double(fullTime(:))))<=1e-12
 diff=abs(double(expected)-double(fullValues));
 maxAbs=max(diff(:));
 maxRel=max(diff(:))/max(max(abs(double(fullValues(:)))),1e-12);
 flattenedVerified=maxRel<=1e-12;
end

info=struct();
info.model=model;info.stop_time_s=0.10;
info.runtime_samples=numel(fullTime);
info.full_generator_bus_dimension=size(fullValues,2);
info.full_generator_bus_time_s=[fullTime(1),fullTime(end)];
info.per_generator_bus_captures=records;
info.per_generator_bus_creator_paths=busPaths;
info.per_generator_bus_object_names=busObjectNames;
info.per_generator_bus_object_elements=busObjects;
info.per_generator_bus_object_errors=busObjectErrors;
info.expected_flattened_channel_names=expectedNames;
info.expected_flattened_channel_units=expectedUnits;
info.flattened_vector_order_verified=flattenedVerified;
info.flattened_vector_order_max_abs_error=maxAbs;
info.flattened_vector_order_max_relative_error=maxRel;
info.measurements_sink_fields={'mGenX.w','mGenX.Vt'};
info.measurements_sink_selects_rotor_angle=false;
info.generator_bus_routed_to_AEFCNativeController=false;
info.controller_physical_measurement_channels=4;
info.full_network_safety_certified=false;
info.interpretation=['This probe branches the existing per-generator Bus Creator outputs to temporary Dataset sinks. ' ...
 'It does not alter the physical network or AEFC controller. The named Dataset elements and Bus objects are ' ...
 'used to recover per-generator field names and units, and are compared against the existing flattened 30-channel ' ...
 'Generators bus. The generator measurement bus remains a model-generated signal source, not an authenticated sensor stream.'];
fp=fullfile(outDir,'native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json');
fid=fopen(fp,'w');assert(fid>0,'AEFC:GenBusNamedProbeIO','Cannot write named bus probe');
fwrite(fid,jsonencode(info,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
fprintf('Named generator bus probe: %d channels; flatten order verified=%d; max rel error=%g.\n', ...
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
function p=relativePath(model,full)
prefix=[model '/'];assert(startsWith(full,prefix));p=extractAfter(full,prefix);
end
function out=extractBusElements(busObj,depth)
out=struct('name',{},'data_type',{},'dimensions',{},'unit',{},'description',{},'nested',{},'error',{});
if depth>4,return;end
try
 els=busObj.Elements;
 for k=1:numel(els)
  e=els(k);nested=struct([]);dt=safeText(e.DataType);
  if startsWith(dt,'Bus:')
   nm=strtrim(extractAfter(dt,'Bus:'));
   try,nested=extractBusElements(evalin('base',nm),depth+1);catch,end
  end
  out(end+1)=struct('name',safeText(e.Name),'data_type',dt, ...
   'dimensions',safeText(e.Dimensions),'unit',safeText(e.Unit), ...
   'description',safeText(e.Description),'nested',nested,'error',''); %#ok<AGROW>
 end
catch ME
 out=struct('name','','data_type','','dimensions','','unit','','description','', ...
  'nested',struct([]),'error',ME.message);
end
end
function rec=extractDataset(ds,gen)
rec=struct('generator',generatorName(gen),'dataset_class',class(ds),'dataset_element_count',0, ...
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
