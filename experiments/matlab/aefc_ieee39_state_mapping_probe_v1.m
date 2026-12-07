function aefc_ieee39_state_mapping_probe_v1
% Map local linearization coordinates to native Simulink block states.
% This is an OFFLINE structural/numerical mapping probe, not an online
% observer, complete DAE decomposition, or safety certificate.
repo=pwd;
outDir=fullfile(repo,'results','ieee39_state_mapping_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
info=struct('status','NOT_STARTED','linearization_success',false, ...
    'linearization_state_dimension',0,'analysis_coordinate_to_simulink_block_map_complete',false, ...
    'analysis_coordinate_to_native_xout_map_complete',false, ...
    'original_vs_analysis_state_trajectory_equivalence_verified',false, ...
    'native_linearization_valid_for_original_solver_mode',false, ...
    'full_physical_state_alignment_verified',false, ...
    'full_state_observability_verified',false,'full_network_safety_certified',false, ...
    'analysis_copy_only',true,'offline_only',true);
try
    cfg=jsondecode(fileread(fullfile(repo,'configs','ieee39_unpriv_r1.json')));
    sourceModel=char(cfg.model);
    sourceFile=fullfile(repo,'results','ieee39_r2024b','IEEE39BusSystem_AEFCUnpriv.slx');
    if exist(sourceFile,'file')~=2
        aefc_ieee39_build_unprivileged;
    end
    assert(exist(sourceFile,'file')==2,'AEFC:StateMapSourceMissing', ...
        'Unprivileged model copy is missing after build.');
    analysisModel=sourceModel;
    analysisFile=sourceFile;
    if bdIsLoaded(analysisModel),close_system(analysisModel,0);end
    load_system(analysisFile);
    info.source_native_model=sourceModel;
    info.analysis_model=analysisModel;
    info.analysis_model_file=strrep(analysisFile,[repo filesep],'');
    info.original_unpriv_model_settings=struct( ...
        'LoadInitialState',safeget(analysisModel,'LoadInitialState'), ...
        'InitialState',safeget(analysisModel,'InitialState'), ...
        'Solver',safeget(analysisModel,'Solver'), ...
        'SolverType',safeget(analysisModel,'SolverType'));
    solverBlocks=findSolverConfigurationBlocks(analysisModel);
    info.solver_configuration_before=solverBlocks;
    assert(~isempty(solverBlocks),'AEFC:StateMapNoSolverConfiguration', ...
        'No Simscape Solver Configuration block was found for local-solver audit.');
    % Simulink Control Design does not support linearization while a
    % Simscape Solver Configuration block uses the sample-based local solver.
    % Disable it ONLY in this disposable analysis copy; preserve the original
    % native model and the experimental plant configuration unchanged.
    set_param(analysisModel,'LoadInitialState','off');
    for k=1:numel(solverBlocks)
        if strcmpi(solverBlocks(k).UseLocalSolver,'on')
            set_param(solverBlocks(k).block,'UseLocalSolver','off');
        end
    end
    info.analysis_model_settings=struct( ...
        'LoadInitialState',safeget(analysisModel,'LoadInitialState'), ...
        'InitialState',safeget(analysisModel,'InitialState'), ...
        'Solver',safeget(analysisModel,'Solver'), ...
        'SolverType',safeget(analysisModel,'SolverType'));
    info.solver_configuration_after=findSolverConfigurationBlocks(analysisModel);
    info.all_analysis_local_solvers_off=all(arrayfun(@(q)strcmpi(q.UseLocalSolver,'off'), ...
        info.solver_configuration_after));
    info.analysis_initial_state_loading_disabled=strcmpi( ...
        info.analysis_model_settings.LoadInitialState,'off');
    assert(info.all_analysis_local_solvers_off,'AEFC:StateMapLocalSolverStillOn', ...
        'At least one analysis-copy Simscape local solver remains enabled.');
    assert(info.analysis_initial_state_loading_disabled,'AEFC:StateMapInitialStateLoad', ...
        'Analysis-copy initial-state loading was not disabled.');
    set_param([analysisModel '/AEFC_NATIVE_CONTROLLER'],'MethodCode','8', ...
        'ExploratoryMode','false');
    set_param([analysisModel '/AEFC_NATIVE_ATTACK_SOURCE'],'ScenarioCode','1', ...
        'Seed','0','AttackScale','1');
    set_param(analysisModel,'SimulationCommand','update');

    % Capture block-state xout on the same disposable model and time horizon.
    simIn=Simulink.SimulationInput(analysisModel);
    simIn=simIn.setModelParameter('StopTime','4.90', ...
        'LoadInitialState','off','SaveState','on', ...
        'StateSaveName','AEFC_STATE_MAP_XOUT','SaveFormat','Dataset', ...
        'ReturnWorkspaceOutputs','on','SignalLogging','off');
    simOut=sim(simIn);
    x=simOut.get('AEFC_STATE_MAP_XOUT');
    assert(isa(x,'Simulink.SimulationData.Dataset'),'AEFC:StateMapXoutMissing', ...
        'Analysis-copy simulation did not return a Dataset state inventory.');
    xoutMat=fullfile(outDir,'analysis_copy_state_xout_v1.mat');
    save(xoutMat,'x','-v7.3');
    analysisEntries=datasetStateRecords(x,analysisModel);
    info.analysis_xout_mat_file=strrep(xoutMat,[repo filesep],'');
    info.analysis_xout_entry_count=numel(analysisEntries);
    info.analysis_xout_scalar_components=sum([analysisEntries.n_signal_components]);
    info.analysis_xout_entries=rmfield(analysisEntries,{'final_values','time'});

    % Use a real simulation snapshot as the operating point, rather than
    % silently accepting the model's possibly stale/invalid InitialState.
    op=operpoint(analysisModel,4.90);
    io(1)=linio([analysisModel '/AEFC_SHIELD_DEMUX'],1,'input');
    io(2)=linio([analysisModel '/AEFC_GENALL_MUX'],1,'output');
    [sys,linop,linfo]=linearize(analysisModel,io,op);
    [A,B,C,D]=ssdata(sys);
    info.linearization_success=true;
    info.linearization_method='Simulink Control Design linearize at 4.90-s pre-fault simulation snapshot';
    info.linearization_state_dimension=size(A,1);
    info.linearization_input_dimension=size(B,2);
    info.linearization_output_dimension=size(C,1);
    info.linearization_sample_time=sys.Ts;
    info.A_is_finite=all(isfinite(A(:)));
    info.B_is_finite=all(isfinite(B(:)));
    info.C_is_finite=all(isfinite(C(:)));
    info.D_is_finite=all(isfinite(D(:)));
    info.state_name_count=numel(sys.StateName);
    info.state_path_available=isprop(sys,'StatePath');
    info.state_unit_available=isprop(sys,'StateUnit');
    names=cellVector(sys.StateName,size(A,1));
    paths=repmat({''},size(A,1),1);
    units=repmat({''},size(A,1),1);
    if isprop(sys,'StatePath'),paths=cellVector(sys.StatePath,size(A,1));end
    if isprop(sys,'StateUnit'),units=cellVector(sys.StateUnit,size(A,1));end
    opStates=[];
    try,opStates=linop.States;catch,end
    info.operating_point_state_count=numel(opStates);
    opRecords=operatingPointStateRecords(opStates);
    info.operating_point_state_fields={};
    if ~isempty(opStates)
        try
            if isstruct(opStates),info.operating_point_state_fields=fieldnames(opStates);
            elseif isobject(opStates),info.operating_point_state_fields=properties(opStates);end
        catch
        end
    end
    nativeInventoryPath=fullfile(repo,'results','ieee39_fullstate_p0', ...
        'original_native_state_inventory.json');
    nativeEntries=struct('name',{},'blockpath',{},'state_class',{}, ...
        'n_signal_components',{},'relative_path',{});
    if exist(nativeInventoryPath,'file')==2
        nativeInfo=jsondecode(fileread(nativeInventoryPath));
        nativeEntries=nativeInfo.state_entries;
        for k=1:numel(nativeEntries)
            nativeEntries(k).relative_path=relativeBlockPath(nativeEntries(k).blockpath);
        end
    end
    info.native_xout_inventory_available=~isempty(nativeEntries);
    info.native_xout_entry_count=numel(nativeEntries);
    stateMap=repmat(struct('coordinate_index',0,'state_name','','state_path','', ...
        'state_unit','','operating_point_index',0,'operating_point_block','', ...
        'operating_point_state_name','','operating_point_sample_type','', ...
        'operating_point_sample_time',NaN,'operating_point_description','', ...
        'operating_point_value_dimension',0,'operating_point_value_finite',false, ...
        'analysis_xout_match_count',0,'analysis_xout_entry_name','', ...
        'analysis_xout_entry_components',0,'native_xout_match_count',0, ...
        'native_xout_entry_name','','native_xout_entry_components',0, ...
        'mapping_status','UNMAPPED'),size(A,1),1);
    for i=1:size(A,1)
        stateMap(i).coordinate_index=i;
        stateMap(i).state_name=names{i};
        stateMap(i).state_path=paths{i};
        stateMap(i).state_unit=units{i};
        opIdx=matchOperatingPointState(opRecords,paths{i},names{i},i,size(A,1));
        if opIdx>0
            q=opRecords(opIdx);
            stateMap(i).operating_point_index=opIdx;
            stateMap(i).operating_point_block=q.Block;
            stateMap(i).operating_point_state_name=q.StateName;
            stateMap(i).operating_point_sample_type=q.SampleType;
            stateMap(i).operating_point_sample_time=q.Ts;
            stateMap(i).operating_point_description=q.Description;
            stateMap(i).operating_point_value_dimension=q.ValueDimension;
            stateMap(i).operating_point_value_finite=q.ValueFinite;
        end
        blockForMap=paths{i};
        if isempty(blockForMap) && opIdx>0,blockForMap=opRecords(opIdx).Block;end
        aIdx=matchDatasetPath(analysisEntries,blockForMap);
        if ~isempty(aIdx)
            stateMap(i).analysis_xout_match_count=numel(aIdx);
            stateMap(i).analysis_xout_entry_name=analysisEntries(aIdx(1)).name;
            stateMap(i).analysis_xout_entry_components=analysisEntries(aIdx(1)).n_signal_components;
        end
        nIdx=matchNativePath(nativeEntries,blockForMap);
        if ~isempty(nIdx)
            stateMap(i).native_xout_match_count=numel(nIdx);
            stateMap(i).native_xout_entry_name=nativeEntries(nIdx(1)).name;
            stateMap(i).native_xout_entry_components=nativeEntries(nIdx(1)).n_signal_components;
        end
        if opIdx>0 && ~isempty(blockForMap) && ~isempty(nIdx)
            stateMap(i).mapping_status='MAPPED_TO_OPERATING_POINT_AND_NATIVE_XOUT_BLOCK';
        elseif opIdx>0 && ~isempty(blockForMap)
            stateMap(i).mapping_status='MAPPED_TO_OPERATING_POINT_BLOCK_ONLY';
        elseif ~isempty(blockForMap)
            stateMap(i).mapping_status='STATEPATH_ONLY_NO_OPERATING_POINT_MATCH';
        end
    end
    info.state_coordinate_map=stateMap;
    info.operating_point_block_mapping_count=sum(arrayfun(@(q) ...
        ~isempty(q.operating_point_block),stateMap));
    info.native_xout_block_mapping_count=sum(arrayfun(@(q) ...
        q.native_xout_match_count>0,stateMap));
    info.analysis_xout_block_mapping_count=sum(arrayfun(@(q) ...
        q.analysis_xout_match_count>0,stateMap));
    info.analysis_coordinate_to_simulink_block_map_complete= ...
        info.operating_point_block_mapping_count==size(A,1);
    info.analysis_coordinate_to_native_xout_map_complete= ...
        info.native_xout_block_mapping_count==size(A,1);
    info.all_linearization_states_have_nonempty_path= ...
        all(arrayfun(@(q)~isempty(q.operating_point_block),stateMap));
    % Compare same-path native and analysis-copy state values at the pre-fault 4.90-s snapshot.
    % A difference is expected if disabling local solver changes numerical
    % state evolution; it is reported, never silently treated as equivalence.
    nativeMat=fullfile(outDir,'original_native_state_xout_v1.mat');
    info.original_native_xout_mat_available=exist(nativeMat,'file')==2;
    if info.original_native_xout_mat_available
        z=load(nativeMat,'x');nativeData=datasetStateRecords(z.x,sourceModel);
        [commonCount,maxRel]=compareDatasetStates(nativeData,analysisEntries,4.90);
        info.original_vs_analysis_common_state_count=commonCount;
        info.original_vs_analysis_max_relative_state_error=maxRel;
        info.original_vs_analysis_state_trajectory_equivalence_verified= ...
            commonCount>0 && isfinite(maxRel) && maxRel<=1e-5;
    else
        info.original_vs_analysis_common_state_count=0;
        info.original_vs_analysis_max_relative_state_error=NaN;
        info.original_vs_analysis_state_trajectory_equivalence_verified=false;
    end
    info.original_solver_has_local_solver=any(arrayfun(@(q) ...
        strcmpi(q.UseLocalSolver,'on'),info.solver_configuration_before));
    info.original_load_initial_state_off=strcmpi( ...
        info.original_unpriv_model_settings.LoadInitialState,'off');
    info.analysis_solver_matches_original=~info.original_solver_has_local_solver;
    info.native_linearization_valid_for_original_solver_mode= ...
        info.analysis_coordinate_to_simulink_block_map_complete && ...
        info.analysis_coordinate_to_native_xout_map_complete && ...
        info.analysis_solver_matches_original && info.original_load_initial_state_off && ...
        info.original_vs_analysis_state_trajectory_equivalence_verified;
    info.full_physical_state_alignment_verified=false;
    info.full_state_observability_verified=false;
    info.full_network_safety_certified=false;
    info.status='PASS_ANALYSIS_COPY_COORDINATE_PROVENANCE_MAP_ONLY';
    if ~info.analysis_coordinate_to_simulink_block_map_complete || ...
            ~info.analysis_coordinate_to_native_xout_map_complete
        info.status='PARTIAL_ANALYSIS_COPY_COORDINATE_PROVENANCE_MAP';
    end
    if ~(info.A_is_finite && info.B_is_finite && info.C_is_finite && info.D_is_finite)
        info.status='LINEARIZATION_NONFINITE_MATRIX';
    end
    matPath=fullfile(outDir,'analysis_copy_local_linearization_v1.mat');
    save(matPath,'A','B','C','D','-v7.3');
    info.linearization_mat_file=strrep(matPath,[repo filesep],'');
    info.interpretation=['StatePath and operating-point block metadata are used to map each linearized coordinate. ' ...
        'The analysis model is a disposable copy with LoadInitialState disabled and Simscape local solvers disabled. ' ...
        'A structural block-path map does not establish equality of local-solver and global-solver dynamics, ' ...
        'does not identify algebraic variables as differential states, and does not establish online observability.'];
catch ME
    info.status='STATE_MAPPING_PROBE_FAILED';
    info.error_id=ME.identifier;
    info.error_message=ME.message;
    info.error_stack=ME.getReport('basic','hyperlinks','off');
end
writejson(fullfile(outDir,'state_mapping_probe_v1.json'),info);
fprintf('IEEE39 state mapping probe: %s; linearization=%d; states=%d; native block maps=%d; full safety=%d\n', ...
    info.status,info.linearization_success,info.linearization_state_dimension, ...
    getfielddef(info,'native_xout_block_mapping_count',0),info.full_network_safety_certified);
try,close_system(char(cfg.model),0);catch,end
end

function records=findSolverConfigurationBlocks(model)
blocks=find_system(model,'LookUnderMasks','all','FollowLinks','on','Type','Block');
records=struct('block',{},'MaskType',{},'ReferenceBlock',{},'UseLocalSolver',{});
for k=1:numel(blocks)
    mt=safeget(blocks{k},'MaskType');
    rb=safeget(blocks{k},'ReferenceBlock');
    if contains(lower(mt),'solver configuration') || ...
            contains(lower(rb),'solver configuration')
        records(end+1)=struct('block',blocks{k},'MaskType',mt, ...
            'ReferenceBlock',rb,'UseLocalSolver',safeget(blocks{k},'UseLocalSolver')); %#ok<AGROW>
    end
end
end

function records=operatingPointStateRecords(states)
records=struct('Block',{},'StateName',{},'SampleType',{},'Ts',{}, ...
    'Description',{},'ValueDimension',{},'ValueFinite',{});
for k=1:numel(states)
    v=getany(states(k),'x');
    records(end+1)=struct('Block',safechar(getany(states(k),'Block')), ...
        'StateName',safechar(getany(states(k),'StateName')), ...
        'SampleType',safechar(getany(states(k),'SampleType')), ...
        'Ts',doubleOrNaN(getany(states(k),'Ts')), ...
        'Description',safechar(getany(states(k),'Description')), ...
        'ValueDimension',numel(v),'ValueFinite',isnumeric(v)&&all(isfinite(v(:)))); %#ok<AGROW>
end
end

function idx=matchOperatingPointState(records,path,name,coordinateIndex,nStates)
idx=0;
if isempty(records),return;end
p=relativeBlockPath(path);
candidates=[];
if ~isempty(p)
    for k=1:numel(records)
        if strcmp(relativeBlockPath(records(k).Block),p)
            candidates(end+1)=k; %#ok<AGROW>
        end
    end
end
if ~isempty(candidates) && ~isempty(name)
    exact=candidates(arrayfun(@(k)strcmp(records(k).StateName,name),candidates));
    if numel(exact)==1,idx=exact(1);return;end
end
if numel(candidates)==1,idx=candidates(1);return;end
% Index alignment is accepted only when the full operating-point state
% vector and linearized state vector have identical dimensions.
if numel(records)==nStates && coordinateIndex<=numel(records)
    q=records(coordinateIndex);
    if isempty(p) || isempty(q.Block) || strcmp(relativeBlockPath(q.Block),p)
        idx=coordinateIndex;
    end
end
end

function records=datasetStateRecords(ds,model)
records=struct('name',{},'blockpath',{},'relative_path',{},'state_class',{}, ...
    'n_samples',{},'n_signal_components',{},'time',{},'final_values',{});
for k=1:ds.numElements
    el=ds.getElement(k);
    nm='';bp='';cl='';t=[];v=[];
    try,nm=char(el.Name);catch,end
    try,bp=char(el.BlockPath.getBlock(1));catch,end
    try,cl=class(el.Values);catch,end
    try,t=double(el.Values.Time(:));v=el.Values.Data;catch,end
    nSamples=numel(t);nComp=0;final=[];
    if isnumeric(v) && nSamples>0
        if size(v,1)==nSamples
            nComp=numel(v)/nSamples;
            vv=reshape(v,nSamples,[]);
            final=double(vv(end,:));
        elseif size(v,ndims(v))==nSamples
            vv=reshape(permute(v,[ndims(v),1:ndims(v)-1]),nSamples,[]);
            nComp=size(vv,2);final=double(vv(end,:));
        end
    end
    records(end+1)=struct('name',nm,'blockpath',bp, ...
        'relative_path',relativeBlockPath(bp),'state_class',cl, ...
        'n_samples',nSamples,'n_signal_components',nComp, ...
        'time',t,'final_values',final); %#ok<AGROW>
end
end

function idx=matchDatasetPath(records,path)
idx=[];
p=relativeBlockPath(path);
if isempty(p),return;end
for k=1:numel(records)
    if strcmp(records(k).relative_path,p),idx(end+1)=k;end %#ok<AGROW>
end
end

function idx=matchNativePath(records,path)
idx=[];
p=relativeBlockPath(path);
if isempty(p),return;end
for k=1:numel(records)
    q=p;
    if isfield(records,'relative_path') && ~isempty(records(k).relative_path)
        rp=records(k).relative_path;
    else
        rp=relativeBlockPath(records(k).blockpath);
    end
    if strcmp(rp,q),idx(end+1)=k;end %#ok<AGROW>
end
end

function [count,maxRel]=compareDatasetStates(native,analysis,tTarget)
count=0;maxRel=0;
for i=1:numel(native)
    j=find(arrayfun(@(q)strcmp(q.relative_path,native(i).relative_path) && ...
        strcmp(q.name,native(i).name),analysis),1);
    if isempty(j),continue;end
    a=sampleState(native(i),tTarget);b=sampleState(analysis(j),tTarget);
    if isempty(a)||isempty(b)||numel(a)~=numel(b)|| ...
            any(~isfinite(a))||any(~isfinite(b)),continue;end
    e=norm(a-b)/max([norm(a),norm(b),1e-12]);
    if isfinite(e),count=count+1;maxRel=max(maxRel,e);end
end
end

function v=sampleState(q,tTarget)
v=[];
if isempty(q.time)||isempty(q.final_values),return;end
% Dataset records retain the final sample for compact JSON; for the 4.90-s
% comparison, the capture stop time is exactly tTarget.
if abs(q.time(end)-tTarget)<=1e-8,v=q.final_values;end
end

function p=relativeBlockPath(p)
p=char(p);
if isempty(p),return;end
parts=strsplit(p,'/');
if numel(parts)>1,p=strjoin(parts(2:end),'/');end
end

function c=cellVector(v,n)
if isempty(v),c=repmat({''},n,1);
elseif ischar(v),c={v};
elseif isstring(v),c=cellstr(v(:));
elseif iscell(v),c=cellfun(@char,v(:),'UniformOutput',false);
else,c=repmat({''},n,1);end
if numel(c)<n,c(end+1:n)={''};elseif numel(c)>n,c=c(1:n);end
end

function v=getany(s,n)
v=[];
try
    if isstruct(s) && isfield(s,n),v=s.(n);
    elseif isobject(s) && isprop(s,n),v=s.(n);end
catch
end
end

function c=safechar(x)
c='';
try
    if ischar(x),c=x;
    elseif isstring(x),c=char(x);
    elseif iscell(x) && numel(x)==1,c=safechar(x{1});
    elseif isobject(x) && isprop(x,'BlockPath')
        c=char(x.BlockPath);
    else,c=char(x);end
catch
    c='';
end
end

function v=safeget(b,p)
try,v=get_param(b,p);if isstring(v),v=char(v);end;catch,v='';end
end

function v=doubleOrNaN(x)
try,v=double(x);if isempty(v),v=NaN;else,v=v(1);end;catch,v=NaN;end
end

function v=getfielddef(s,n,d)
if isfield(s,n),v=s.(n);else,v=d;end
end

function writejson(path,obj)
fid=fopen(path,'w');assert(fid>0,'AEFC:StateMapIO','Cannot write %s',path);
c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fwrite(fid,jsonencode(obj,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');
end
