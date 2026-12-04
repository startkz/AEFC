function aefc_ieee39_generator_measurement_bus_named_runtime_probe_v3
% Non-invasive IEEE39 runtime audit for all 30 generator measurement outputs.
% V3 fixes V2's incorrect role test: a PS-Simulink Converter path is not the
% physical sensor identity. V3 traces its Simscape conserving port to the
% actual measurement block and infers the full-bus column permutation from
% time-series equality. It records, but never guesses, unresolved units.
repo=pwd;resDir=fullfile(repo,'results','ieee39_r2024b');
outDir=fullfile(repo,'results','ieee39_safety_mapping');
if ~exist(outDir,'dir'),mkdir(outDir);end
aefc_ieee39_build_stress;
model='IEEE39BusSystem_AEFCStress';
load_system(fullfile(resDir,[model '.slx']));
ctrl=[model '/AEFC_NATIVE_CONTROLLER'];
harness=[model '/AEFC_NATIVE_ATTACK_SOURCE'];
set_param(ctrl,'MethodCode','8','ExploratoryMode','false');
set_param(harness,'ScenarioCode','1','Seed','80','AttackScale','1','StressAmplitude','0');
try,set_param(model,'SimulationCommand','update');catch,end
roleNames={'rotor_speed','terminal_voltage','rotor_electrical_angle'};
roleTerms={'rotor velocity','terminal voltage','rotor electrical angle'};
signalLabels={'w','Vt','theta'};
generatorNames={'mGen1@Bus39','mGen2@Bus31','mGen3@Bus32','mGen4@Bus33', ...
 'mGen5@Bus34','mGen6@Bus35','mGen7@Bus36','mGen8@Bus37','mGen9@Bus38','mGen10@Bus30'};
generatorPaths={'Gen1@Bus39','Gen2@Bus31','Gen3@Bus32','Gen4@Bus33','Gen5@Bus34', ...
 'Gen6@Bus35','Gen7@Bus36','Gen8@Bus37','Gen9@Bus38','Gen10@Bus30'};
varNames=cell(10,3);provenance=cell(10,1);busPaths=cell(10,1);
sourceMeta=cell(10,3);
for g=1:10
 genPath=[model '/Generators/' generatorPaths{g}];
 bc=[genPath '/Bus Creator'];busPaths{g}=bc;
 bcPH=get_param(bc,'PortHandles');
 assert(numel(bcPH.Inport)==3,'AEFC:V3BusInputCount','Unexpected Bus Creator input count: %s',bc);
 inputRecords=repmat(struct('role','','input_index',0,'signal_label','', ...
  'converter_block_path','','converter_output_port','','measurement_source_block_path','', ...
  'measurement_source_name','','measurement_source_role_verified',false, ...
  'unit','','unit_source','','unit_verified',false, ...
  'converter_output_unit','','converter_output_unit_verified',false, ...
  'source_physical_unit','','source_physical_unit_verified',false),3,1);
 for k=1:3
  lineH=get_param(bcPH.Inport(k),'Line');
  assert(lineH>0,'AEFC:V3MissingBusLine','Missing Bus Creator source line: %s input %d',bc,k);
  srcHandle=get_param(lineH,'SrcBlockHandle');
  srcPath=getfullname(srcHandle);
  srcPort=safeText(get_param(lineH,'SrcPort'));
  lineName=safeText(get_param(lineH,'Name'));
  assert(~isempty(srcPath)&&~isempty(srcPort),'AEFC:V3SourceEndpoint','Missing source endpoint');
  [sensorPath,sensorName,roleVerified,connectionAudit]=resolvePhysicalMeasurementSource(srcPath,roleTerms{k});
  [converterUnit,converterUnitSource,converterUnitVerified,converterUnitAudit]=resolveCompiledUnit(srcPath);
  [sourceUnit,sourceUnitSource,sourceUnitVerified,sourceUnitAudit]=resolveCompiledUnit(sensorPath);
  unit=converterUnit;unitSource=converterUnitSource;
  unitVerified=logical(converterUnitVerified && sourceUnitVerified && ...
      ~isempty(sourceUnit) && strcmpi(strtrim(sourceUnit),strtrim(converterUnit)));
  sinkName=sprintf('AEFC_GENBUS_V3_%02d_CH%02d',g,k);
  sinkPath=[genPath '/' sinkName];
  if getSimulinkBlockHandle(sinkPath)>0,delete_block(sinkPath);end
  y0=100+55*(k-1);
  add_block('simulink/Sinks/To Workspace',sinkPath, ...
   'VariableName',sinkName,'SaveFormat','Timeseries', ...
   'MaxDataPoints','inf','Decimation','1','Position',[1180 y0 1350 y0+30]);
  add_line(genPath,[relativePath(genPath,srcPath) '/' srcPort],[sinkName '/1'],'autorouting','on');
  inputRecords(k)=struct('role',roleNames{k},'input_index',k, ...
   'signal_label',lineName,'converter_block_path',srcPath,'converter_output_port',srcPort, ...
   'measurement_source_block_path',sensorPath,'measurement_source_name',sensorName, ...
   'measurement_source_role_verified',roleVerified,'unit',unit, ...
   'unit_source',unitSource,'unit_verified',unitVerified, ...
   'converter_output_unit',converterUnit,'converter_output_unit_verified',converterUnitVerified, ...
   'source_physical_unit',sourceUnit,'source_physical_unit_verified',sourceUnitVerified);
  varNames{g,k}=sinkName;
  sourceMeta{g,k}=struct('connection_audit',connectionAudit, ...
   'converter_unit_audit',converterUnitAudit,'source_unit_audit',sourceUnitAudit);
 end
 provenance{g}=inputRecords;
end
% Capture the original top-level 30-channel Generators bus without rewiring it.
fullSink=[model '/AEFC_GEN_MEAS_BUS_V3_FULL'];
if getSimulinkBlockHandle(fullSink)>0,delete_block(fullSink);end
add_block('simulink/Sinks/To Workspace',fullSink, ...
 'VariableName','AEFC_GEN_MEAS_BUS_V3_FULL','SaveFormat','Structure With Time', ...
 'MaxDataPoints','inf','Decimation','1','Position',[950 120 1150 160]);
add_line(model,'Generators/1','AEFC_GEN_MEAS_BUS_V3_FULL/1','autorouting','on');
% Force an update so compiled signal-unit metadata can be queried.
try,set_param(model,'SimulationCommand','update');catch,end
set_param(model,'SimscapeLogType','all','SimscapeLogName','AEFC_GENBUS_V3_SIMLOG');
in=Simulink.SimulationInput(model);
in=in.setModelParameter('StopTime','0.35','ReturnWorkspaceOutputs','on');
out=sim(in);
fullBus=out.get('AEFC_GEN_MEAS_BUS_V3_FULL');
[fullValues,fullTime]=extractStructWithTime(fullBus);
logNode=[];try,logNode=out.get('AEFC_GENBUS_V3_SIMLOG');catch,end
if ~isa(logNode,'simscape.logging.Node'),try,logNode=simscape.logging.getSimulationLog(model);catch,end,end
simscapeSeries=collectGeneratorSimscapeSeries(logNode,generatorPaths);
assert(~isempty(fullValues)&&numel(fullTime)>=2,'AEFC:V3FullBusCapture','Full generator bus capture failed');
expected=[];expectedNames={};expectedUnits={};expectedRoles={};expectedSourcePaths={};
channelMap=repmat(struct('candidate_channel_index',0,'generator','','role','', ...
 'signal_label','','measurement_source_block_path','','converter_block_path','', ...
 'converter_output_port','','unit','','unit_source','','unit_verified',false, ...
 'converter_output_unit','','converter_output_unit_verified',false, ...
 'source_physical_unit','','source_physical_unit_verified',false, ...
 'full_generator_bus_column',0,'max_abs_match_error',NaN,'relative_match_error',NaN, ...
 'simscape_unit_match_path','','simscape_unit_match_error',NaN),30,1);
idx=0;records=cell(10,1);expectedTime=[];
for g=1:10
 rec=struct('generator',generatorNames{g},'channel_count',3,'time_s',[], ...
  'elements',struct('role',{},'signal_label',{},'unit',{},'values',{}, ...
  'converter_output_unit',{},'source_physical_unit',{}, ...
  'measurement_source_block_path',{},'converter_block_path',{},'converter_output_port',{}, ...
   'simscape_unit_match_path',{},'simscape_unit_match_error',{}));
 for k=1:3
  raw=out.get(varNames{g,k});
  [data,t,tsUnit,err]=extractSignal(raw);
  assert(isempty(err),'AEFC:V3SignalCapture','Capture error %s: %s',varNames{g,k},err);
  data=double(data(:));t=double(t(:));
  assert(numel(data)==numel(t)&&numel(t)>=2,'AEFC:V3SignalShape','Non-scalar/short signal %s',varNames{g,k});
  if isempty(rec.time_s),rec.time_s=t;else
   assert(numel(t)==numel(rec.time_s)&&max(abs(t-rec.time_s))<=1e-12,'AEFC:V3TimeMismatch','Per-gen time mismatch');
  end
  p=provenance{g}(k);meta=sourceMeta{g,k};
  converterOutputUnit=p.converter_output_unit;
  converterUnitVerified=p.converter_output_unit_verified;
  if isempty(converterOutputUnit)&&~isempty(tsUnit)
   converterOutputUnit=tsUnit;converterUnitVerified=true;
  end
  sourcePhysicalUnit=p.source_physical_unit;
  sourceUnitVerified=p.source_physical_unit_verified;
  simMatch=matchGeneratorSimscapeUnit(simscapeSeries,generatorPaths{g},p.measurement_source_block_path,data,t);
  if isempty(sourcePhysicalUnit)&&~isempty(simMatch.unit)
   sourcePhysicalUnit=simMatch.unit;sourceUnitVerified=true;
  end
  unit=converterOutputUnit;unitSource=p.unit_source;
  unitVerified=logical(converterUnitVerified && sourceUnitVerified && ...
      ~isempty(sourcePhysicalUnit) && strcmpi(strtrim(sourcePhysicalUnit),strtrim(converterOutputUnit)));
  rec.elements(k)=struct('role',roleNames{k},'signal_label',p.signal_label, ...
   'unit',unit,'values',data,'converter_output_unit',converterOutputUnit, ...
   'source_physical_unit',sourcePhysicalUnit,'measurement_source_block_path',p.measurement_source_block_path, ...
   'simscape_unit_match_path',simMatch.path,'simscape_unit_match_error',simMatch.relative_error, ...
   'converter_block_path',p.converter_block_path,'converter_output_port',p.converter_output_port);
  if isempty(expected),expected=data;else,expected(:,end+1)=data;end %#ok<AGROW>
  expectedNames{end+1}=[generatorNames{g} '.' p.signal_label]; %#ok<AGROW>
  expectedUnits{end+1}=unit;expectedRoles{end+1}=roleNames{k};expectedSourcePaths{end+1}=p.measurement_source_block_path; %#ok<AGROW>
  idx=idx+1;
  channelMap(idx)=struct('candidate_channel_index',idx,'generator',generatorNames{g}, ...
   'role',roleNames{k},'signal_label',p.signal_label, ...
   'measurement_source_block_path',p.measurement_source_block_path, ...
   'converter_block_path',p.converter_block_path,'converter_output_port',p.converter_output_port, ...
   'unit',unit,'unit_source',unitSource,'unit_verified',logical(unitVerified), ...
   'converter_output_unit',converterOutputUnit,'converter_output_unit_verified',logical(converterUnitVerified), ...
   'source_physical_unit',sourcePhysicalUnit,'source_physical_unit_verified',logical(sourceUnitVerified), ...
   'full_generator_bus_column',0,'max_abs_match_error',NaN,'relative_match_error',NaN, ...
   'simscape_unit_match_path',simMatch.path,'simscape_unit_match_error',simMatch.relative_error);
 end
 records{g}=rec;
 if isempty(expectedTime),expectedTime=rec.time_s;end
 assert(numel(rec.time_s)==numel(expectedTime)&&max(abs(rec.time_s(:)-expectedTime(:)))<=1e-12, ...
  'AEFC:V3CrossGeneratorTime','Generator time bases differ');
end
assert(isequal(size(expected),size(fullValues)),'AEFC:V3BusShape','Expected taps and top-level bus dimensions differ');
assert(numel(expectedTime)==numel(fullTime)&&max(abs(expectedTime(:)-fullTime(:)))<=1e-12, ...
 'AEFC:V3BusTime','Expected taps and top-level bus timestamps differ');
% Identify the bus-column permutation by one-to-one time-series matching.
nch=size(expected,2);cost=inf(nch,nch);scale=max(1,max(abs(fullValues),[],1));
for i=1:nch
 for j=1:nch
  cost(i,j)=max(abs(expected(:,i)-fullValues(:,j)))/scale(j);
 end
end
[bestRel,bestCol]=min(cost,[],2);
[~,bestRowForCol]=min(cost,[],1);
reciprocalAssignment=bestRowForCol(bestCol(:));
uniqueAssignment=numel(unique(bestCol))==nch && isequal(double(reciprocalAssignment(:)),(1:nch)');
matchTolerance=1e-10;
flattenedVerified=uniqueAssignment && all(bestRel<=matchTolerance);
for i=1:nch
 j=bestCol(i);
 channelMap(i).full_generator_bus_column=j;
 channelMap(i).max_abs_match_error=max(abs(expected(:,i)-fullValues(:,j)));
 channelMap(i).relative_match_error=bestRel(i);
end
sourceRoleVerified=true;
for g=1:10
 for k=1:3
  sourceRoleVerified=sourceRoleVerified && provenance{g}(k).measurement_source_role_verified && ...
      strcmp(provenance{g}(k).signal_label,signalLabels{k}) && ...
      provenance{g}(k).input_index==k;
 end
end
labelsPresent=all(arrayfun(@(x)~isempty(x.signal_label),[provenance{:}]));
unitsComplete=all([channelMap.unit_verified]) && all(arrayfun(@(x)~isempty(x.unit),channelMap));
info=struct();
info.model=model;info.release='MATLAB R2024b';info.stop_time_s=0.35;
info.scenario_code=1;info.seed=80;info.controller_method_code=8;
info.exploratory_mode=false;info.attack_scale=1;info.stress_amplitude=0;
info.capture_type='non-invasive individual Bus Creator source-line taps plus top-level generator bus';
info.runtime_samples=numel(fullTime);info.runtime_sample_period_s=fullTime(2)-fullTime(1);
info.full_generator_bus_dimension=size(fullValues,2);
info.full_generator_bus_time_s=[fullTime(1),fullTime(end)];
info.per_generator_channel_captures=records;info.per_generator_bus_creator_paths=busPaths;
info.per_generator_bus_input_provenance=provenance;info.channel_map=channelMap;
info.expected_flattened_channel_names=expectedNames;info.expected_flattened_channel_units=expectedUnits;
info.expected_flattened_channel_roles=expectedRoles;info.expected_source_measurement_paths=expectedSourcePaths;
info.source_role_order_verified=sourceRoleVerified;
info.flattened_vector_order_verified=flattenedVerified;
info.flattened_vector_is_identity_order=all(bestCol(:)==(1:nch)');
info.flattened_vector_column_permutation=bestCol(:)';
info.flattened_vector_order_max_relative_error=max(bestRel);
info.flattened_vector_order_max_abs_error=max([channelMap.max_abs_match_error]);
info.flattened_assignment_unique=uniqueAssignment;
info.source_signal_labels_present=labelsPresent;
info.unit_metadata_complete=unitsComplete;
info.converter_output_units_complete=all([channelMap.converter_output_unit_verified]);
info.converter_output_unit_count=sum([channelMap.converter_output_unit_verified]);
info.unit_resolution_count=sum([channelMap.unit_verified]);
info.unit_semantics_verified=unitsComplete;
info.unit_resolution_method='A converter Unit parameter proves the numeric output-unit setting only. A physical quantity unit is accepted only when independently available from the measurement source or a matching Simscape log series; no magnitude-based inference.';
info.simscape_generator_series_candidate_count=numel(simscapeSeries);
info.simscape_unit_match_count=sum(arrayfun(@(x)~isempty(x.simscape_unit_match_path),channelMap));
info.source_metadata=sourceMeta;
info.original_bus_creator_signal_labels_modified=false;
info.original_measurement_bus_fields_modified=false;
info.controller_wiring_modified=false;
info.measurements_sink_fields={'mGenX.w','mGenX.Vt'};
info.measurements_sink_selects_rotor_angle=false;
info.generator_bus_routed_to_AEFCNativeController=false;
info.controller_physical_measurement_channels=4;
info.sensor_integrity_verified=false;info.sensor_error_bounds_verified=false;
info.full_network_safety_certified=false;
info.interpretation=['V3 traces each Bus Creator input to its connected physical Simscape measurement block, verifies role identity, ' ...
 'and finds the top-level 30-vector column permutation by unique time-series matching. The PS-Simulink Converter Unit=1 ' ...
 'parameter is recorded as an output setting, not treated as proof of the physical source units. The physical source-unit ' ...
 'semantics remain pending unless independently exposed by source metadata or matching Simscape logs. This is a candidate-channel mapping, ' ...
 'not a sensor trust, full-state observability, or full-network safety certificate.'];
fp=fullfile(outDir,'native_ieee39_generator_measurement_bus_named_runtime_probe_v3.json');
fid=fopen(fp,'w');assert(fid>0,'AEFC:V3ProbeIO','Cannot write V3 probe');
fwrite(fid,jsonencode(info,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
fprintf('IEEE39 generator measurement V3: channels=%d; role=%d; bus-column-map=%d; units=%d/30; relerr=%.3g.\\n', ...
 nch,sourceRoleVerified,flattenedVerified,info.unit_resolution_count,info.flattened_vector_order_max_relative_error);
try,close_system(model,0);catch,end
end

function [sensorPath,sensorName,ok,audit]=resolvePhysicalMeasurementSource(converterPath,expectedTerm)
sensorPath='';sensorName='';ok=false;audit=struct('connection_ports',[],'candidate_blocks',{{}},'error','');
try
 ph=get_param(converterPath,'PortHandles');candidates={};
 for field={'LConn','RConn'}
  f=field{1};
  if ~isfield(ph,f),continue;end
  hs=ph.(f);
  for q=1:numel(hs)
   lh=get_param(hs(q),'Line');
   if isempty(lh)||~isnumeric(lh)||lh<=0,continue;end
   for prop={'SrcBlockHandle','DstBlockHandle'}
    h=get_param(lh,prop{1});
    if isempty(h)||~isnumeric(h),continue;end
    h=h(:)';
    for z=h
     if z<=0,continue;end
     p='';try,p=getfullname(z);catch,end
     if isempty(p)||strcmp(p,converterPath),continue;end
     candidates{end+1}=p; %#ok<AGROW>
    end
   end
  end
 end
 candidates=unique(candidates,'stable');
 audit.candidate_blocks=candidates;
 for q=1:numel(candidates)
  [~,nm]=fileparts(candidates{q});
  if contains(lower(nm),lower(expectedTerm))
   sensorPath=candidates{q};sensorName=nm;ok=true;break;
  end
 end
catch ME
 audit.error=ME.message;
end
end

function [unit,source,verified,audit]=resolveCompiledUnit(blockPath)
unit='';source='';verified=false;
audit=struct('dialog_parameter_names',{{}},'unit_dialog_parameters',struct(), ...
 'mask_names',{{}},'mask_unit_parameters',struct(),'compiled_port_units',struct(), ...
 'errors',{{}});
try
 dp=get_param(blockPath,'DialogParameters');
 if isstruct(dp)
  names=fieldnames(dp);audit.dialog_parameter_names=names;
  for i=1:numel(names)
   if contains(lower(names{i}),'unit')
    try,audit.unit_dialog_parameters.(names{i})=safeText(get_param(blockPath,names{i}));catch,end
   end
  end
 end
catch ME,audit.errors{end+1}=['DialogParameters: ' ME.message];end
try
 names=get_param(blockPath,'MaskNames');vals=get_param(blockPath,'MaskValues');
 if ischar(names),names={names};end
 if ischar(vals),vals={vals};end
 audit.mask_names=names;
 for i=1:min(numel(names),numel(vals))
  if contains(lower(names{i}),'unit')
   audit.mask_unit_parameters.(names{i})=safeText(vals{i});
  end
 end
catch ME,audit.errors{end+1}=['MaskNames: ' ME.message];end
try
 u=get_param(blockPath,'CompiledPortUnits');
 audit.compiled_port_units=u;
 if isstruct(u)&&isfield(u,'Outport')&&~isempty(u.Outport)
  v=u.Outport;
  if iscell(v),v=v{1};elseif isstring(v),v=char(v(1));end
  v=safeText(v);
  if ~isempty(v)&&~strcmpi(v,'inherit')
   unit=v;source='CompiledPortUnits.Outport';verified=true;return;
  end
 end
catch ME,audit.errors{end+1}=['CompiledPortUnits: ' ME.message];end
% If the converter exposes a single explicit unit parameter, preserve it.
if isstruct(audit.unit_dialog_parameters)
 names=fieldnames(audit.unit_dialog_parameters);
 for i=1:numel(names)
  v=safeText(audit.unit_dialog_parameters.(names{i}));
  if ~isempty(v)&&~strcmpi(v,'inherit')
   unit=v;source=['DialogParameters.' names{i}];verified=true;return;
  end
 end
end
if isstruct(audit.mask_unit_parameters)
 names=fieldnames(audit.mask_unit_parameters);
 for i=1:numel(names)
  v=safeText(audit.mask_unit_parameters.(names{i}));
  if ~isempty(v)&&~strcmpi(v,'inherit')
   unit=v;source=['Mask.' names{i}];verified=true;return;
  end
 end
end
end

function rows=collectGeneratorSimscapeSeries(logNode,generatorPaths)
rows=struct('path',{},'unit',{},'time_s',{},'values',{});
if ~isa(logNode,'simscape.logging.Node'),return;end
% Restrict traversal to the Generators subtree. Walking the complete
% IEEE39 Simscape log includes the large Grid network and is unnecessary
% for these 30 generator measurement-source unit checks.
genNode=[];
try,genNode=logNode.Generators;catch,end
if ~isa(genNode,'simscape.logging.Node')
 names=properties(logNode);
 for q=1:numel(names)
  if strcmpi(names{q},'Generators')
   try,genNode=logNode.(names{q});catch,end
   break;
  end
 end
end
if ~isa(genNode,'simscape.logging.Node'),return;end
stack={genNode};paths={'Generators'};head=1;visited=0;maxNodes=30000;maxDepth=20;
while head<=numel(stack)&&visited<maxNodes
 nd=stack{head};parent=paths{head};head=head+1;visited=visited+1;
 if numel(strsplit(parent,'/'))>maxDepth,continue;end
 names=properties(nd);
 for j=1:numel(names)
  key=names{j};child=[];try,child=nd.(key);catch,end
  if isa(child,'simscape.logging.Node')
   stack{end+1}=child;paths{end+1}=[parent '/' key]; %#ok<AGROW>
  elseif isa(child,'simscape.logging.Series')&&strcmp(key,'series')
   relevant=false;
   for g=1:numel(generatorPaths)
    if contains(parent,generatorPaths{g}),relevant=true;break;end
   end
   if ~relevant,continue;end
   try
    unit=char(child.unit);tt=double(time(child));vv=double(values(child));
    if isempty(tt)||isempty(vv),continue;end
    tt=tt(:);sz=size(vv);tdv=find(sz==numel(tt),1,'first');
    if ~isempty(tdv)
     order=[tdv,setdiff(1:ndims(vv),tdv,'stable')];vv=permute(vv,order);vv=reshape(vv,numel(tt),[]);
    elseif mod(numel(vv),numel(tt))==0
     vv=reshape(vv,numel(tt),[]);
    else,continue;end
    [tt,ia]=unique(tt,'stable');vv=vv(ia,:);
    if numel(tt)<2,continue;end
    rows(end+1)=struct('path',[parent '/' key],'unit',unit, ...
     'time_s',tt(:),'values',double(vv)); %#ok<AGROW>
   catch
   end
  end
 end
end
end

function out=matchGeneratorSimscapeUnit(rows,generatorPath,sensorBlockPath,data,t)
out=struct('path','','unit','','relative_error',inf);
[~,sensorName]=fileparts(sensorBlockPath);
for i=1:numel(rows)
 p=rows(i).path;
 if ~contains(p,generatorPath)||~contains(lower(p),lower(sensorName)),continue;end
 v=rows(i).values;
 if size(v,2)~=1,continue;end
 if min(t)<min(rows(i).time_s)-1e-10||max(t)>max(rows(i).time_s)+1e-10,continue;end
 vi=interp1(rows(i).time_s,v,t,'linear');
 er=max(abs(double(data(:))-double(vi(:))));
 rel=er/max(1,max(abs(double(data(:)))));
 if rel<out.relative_error
  out.path=p;out.unit=rows(i).unit;out.relative_error=rel;
 end
end
if out.relative_error>1e-8
 out.unit='';
end
end

function p=relativePath(parent,child)
prefix=[parent '/'];
if startsWith(child,prefix),p=child(numel(prefix)+1:end);else,p=child;end
end
function [data,t,unit,err]=extractSignal(v)
data=[];t=[];unit='';err='';
try
 if isa(v,'Simulink.SimulationData.Signal'),v=v.Values;end
 if isa(v,'timeseries')
  data=double(v.Data);t=double(v.Time(:));
  try,unit=safeText(v.DataInfo.Units);catch,end
 elseif isstruct(v)&&isfield(v,'time')&&isfield(v,'signals')
  t=double(v.time(:));data=double(v.signals.values);
  try,unit=safeText(v.signals.label);catch,end
 elseif isnumeric(v),data=double(v);
 else,err=['unsupported values class: ' class(v)];end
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
if ischar(v),x=v;elseif isstring(v),x=char(v);elseif isnumeric(v),x=mat2str(v);elseif isempty(v),x='';else,try,x=char(v);catch,x='';end,end
end