function aefc_ieee39_sensorized_linearization_probe_v1(model,voltageRecords,currentRecords,currentMatchRows,sensorOut)
% Linearize the 133-sensor IEEE39 stress-model copy and map every C-output
% channel to its physical sensor and native Simscape series path.
% The model is an offline disposable copy. Local-solver settings are changed
% only in memory and the model is closed without saving by the caller.
repo=pwd;outDir=fullfile(repo,'results','ieee39_state_mapping_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
info=struct('status','NOT_STARTED','model',model,'offline_only',true, ...
    'linearization_success',false,'full_physical_state_alignment_verified',false, ...
    'full_state_observability_verified',false,'full_network_safety_certified',false);
try
    assert(numel(voltageRecords)==41&&numel(currentRecords)==92, ...
        'AEFC:SensorizedLinSensorCount','Expected 41 voltage and 92 current sensors.');
    assert(numel(currentMatchRows)==92,'AEFC:SensorizedLinCurrentAudit', ...
        'Current reconciliation rows do not match the 92 current sensors.');
    xout=[];
    try,xout=sensorOut.get('AEFC_FG_SENSOR_XOUT');catch,end
    assert(isa(xout,'Simulink.SimulationData.Dataset'), ...
        'AEFC:SensorizedLinXout','Sensorized original-solver run did not return state xout.');
    xoutPath=fullfile(outDir,'sensorized_original_solver_xout_v1.mat');
    save(xoutPath,'xout','-v7.3');
    nativeStateRows=datasetStateRecords(xout,model);
    originalRows=struct('name',{},'blockpath',{},'relative_path',{}, ...
        'n_samples',{},'n_signal_components',{},'final_values',{});
    originalMat=fullfile(repo,'results','ieee39_fullstate_p0','original_native_state_xout_v1.mat');
    if exist(originalMat,'file')==2
        originalLoaded=load(originalMat,'x');
        originalRows=datasetStateRecords(originalLoaded.x,'IEEE39BusSystem');
    end
    info.original_native_xout_available=~isempty(originalRows);
    info.original_native_xout_entry_count=numel(originalRows);
    info.sensorized_local_solver_xout_mat_file=strrep(xoutPath,[repo filesep],'');
    info.original_native_xout_mat_file=strrep(originalMat,[repo filesep],'');
    info.original_solver_xout_entry_count=numel(nativeStateRows);
    info.original_solver_xout_scalar_components=sum([nativeStateRows.n_signal_components]);

    info.load_initial_state_before=safeget(model,'LoadInitialState');
    info.initial_state_expression=safeget(model,'InitialState');
    info.global_solver_before=safeget(model,'Solver');
    info.global_solver_type_before=safeget(model,'SolverType');
    solverBefore=findSolverConfigurationBlocks(model);
    info.solver_configuration_before=solverBefore;
    assert(~isempty(solverBefore),'AEFC:SensorizedLinNoSolverConfig', ...
        'No Simscape Solver Configuration block was found.');
    set_param(model,'LoadInitialState','off');
    for k=1:numel(solverBefore)
        if strcmpi(solverBefore(k).UseLocalSolver,'on')
            set_param(solverBefore(k).block,'UseLocalSolver','off');
        end
    end
    solverAfter=findSolverConfigurationBlocks(model);
    info.load_initial_state_after=safeget(model,'LoadInitialState');
    info.solver_configuration_after=solverAfter;
    info.all_analysis_local_solvers_off=all(arrayfun(@(q) ...
        strcmpi(q.UseLocalSolver,'off'),solverAfter));
    info.original_solver_used_local_solver=any(arrayfun(@(q) ...
        strcmpi(q.UseLocalSolver,'on'),solverBefore));
    assert(info.all_analysis_local_solvers_off,'AEFC:SensorizedLinLocalSolver', ...
        'Analysis copy still has a local solver enabled.');

    % Four independent shield-correction inputs are placed at the actual
    % nonvirtual plant injection sums. Goto/From blocks are virtual routing
    % elements and are not valid linearization I/O points in this model.
    inputNames={'Pref_correction_1','Pref_correction_2', ...
        'Pref_correction_3','Pref_correction_4'};
    inputPointBlocks=cell(4,1);
    for k=1:4
        sumName=sprintf('AEFC_NATIVE_SUM_%02d',k);
        sumCandidates=find_system(model,'LookUnderMasks','all', ...
            'FollowLinks','on','SearchDepth',Inf,'Name',sumName);
        assert(numel(sumCandidates)==1,'AEFC:SensorizedLinInputBlock', ...
            'Expected exactly one native injection sum block named %s; found %d.', ...
            sumName,numel(sumCandidates));
        sumPath=char(sumCandidates{1});
        ph=get_param(sumPath,'PortHandles');
        assert(isfield(ph,'Inport')&&numel(ph.Inport)>=3, ...
            'AEFC:SensorizedLinInputPort', ...
            'Native injection block %s does not expose reference, shield and attack input ports.',sumPath);
        inputPointBlocks{k}=sumPath;
    end
    % Place each independent linearization input directly at the native
    % shield-correction input (port 2) of its +++ injection Sum block.
    % Port 1 is the original reference and port 3 is the attack contribution.
    for k=1:4
        sumInputs=safeget(inputPointBlocks{k},'Inputs');
        assert(strcmp(sumInputs,'+++'),'AEFC:SensorizedLinInputPolarity', ...
            'Native injection sum %s is not an all-positive three-input sum.', ...
            inputPointBlocks{k});
        sumPorts=get_param(inputPointBlocks{k},'PortHandles');
        assert(isfield(sumPorts,'Inport')&&numel(sumPorts.Inport)>=3, ...
            'AEFC:SensorizedLinInputPort','Native injection sum %s lacks input port 2.', ...
            inputPointBlocks{k});
    end
    % linio(block,port,'input') refers to an OUTPUT port of block, not
    % an input port of the native Sum block. Insert unity-gain blocks in the
    % four shield-correction signal branches so the perturbation point is a
    % valid, nonvirtual output signal exactly at Sum input port 2.
    inputInjectionGainBlocks=cell(4,1);
    inputInjectionGainMetadata=repmat(struct('sum_block','','sum_input_port',2, ...
        'source_block','','source_output_port',0,'gain_block','','gain_value',1, ...
        'gain_output_port',1),4,1);
    for k=1:4
        [inputInjectionGainBlocks{k},inputInjectionGainMetadata(k)]= ...
            insertLinearizationInjectionGain(inputPointBlocks{k},k);
    end
    ioBlockPaths=cell(0,1); ioPortNumbers=zeros(0,1); ioTypes=cell(0,1);
    for k=1:4
        ioBlockPaths{k,1}=inputInjectionGainBlocks{k};
        ioPortNumbers(k,1)=1;
        ioTypes{k,1}='input';
    end
    info.input_point_block_paths=inputPointBlocks;
    info.input_point_port_numbers=2*ones(4,1);
    info.shield_correction_sum_input_port_numbers=2*ones(4,1);
    info.input_point_semantics= ...
        'Independent additive perturbation at the output of a unity-gain block inserted in the signal branch feeding native +++ Sum input port 2; the native plant signal is unchanged.';
    info.input_injection_gain_blocks=inputInjectionGainBlocks;
    info.input_injection_gain_metadata=inputInjectionGainMetadata;
    outputMap=repmat(struct('output_point_index',0,'output_scalar_start',0, ...
        'output_scalar_end',0,'sensor_id',0,'sensor_type','','variable_name','', ...
        'unit','','bus_section','','logical_bus','','component','', ...
        'component_port','','bus_port','','reference_bus_ports','', ...
        'reference_simscape_series_paths',{{}},'phase_permutation','', ...
        'polarity_sign',0,'converter_block',''),133,1);
    outputNames=cell(0,1);scalarIndex=0;ioPointIndex=4;
    for i=1:numel(voltageRecords)
        rec=voltageRecords(i);
        ioPointIndex=ioPointIndex+1;
        ioBlockPaths{ioPointIndex,1}=rec.converter_block;
        ioPortNumbers(ioPointIndex,1)=1;
        ioTypes{ioPointIndex,1}='output';
        first=scalarIndex+1;last=scalarIndex+3;
        for ph=1:3
            scalarIndex=scalarIndex+1;
            outputNames{scalarIndex,1}=sprintf('%s_phase%d',rec.variable_name,ph); %#ok<AGROW>
        end
        outputMap(i)=struct('output_point_index',ioPointIndex, ...
            'output_scalar_start',first,'output_scalar_end',last, ...
            'sensor_id',rec.sensor_id,'sensor_type','bus_voltage', ...
            'variable_name',rec.variable_name,'unit','V', ...
            'bus_section',rec.bus_section,'logical_bus',rec.logical_bus, ...
            'component','','component_port','','bus_port',rec.bus_port, ...
            'reference_bus_ports',[rec.bus_section '.' rec.bus_port], ...
            'reference_simscape_series_paths',{{[model '/Grid/' rec.bus_section '/Vt/series']}}, ...
            'phase_permutation','not_independently_verified','polarity_sign',0, ...
            'converter_block',rec.converter_block);
    end
    for i=1:numel(currentRecords)
        rec=currentRecords(i);match=currentMatchRows(i);
        ioPointIndex=ioPointIndex+1;
        ioBlockPaths{ioPointIndex,1}=rec.converter_block;
        ioPortNumbers(ioPointIndex,1)=1;
        ioTypes{ioPointIndex,1}='output';
        first=scalarIndex+1;last=scalarIndex+3;
        for ph=1:3
            scalarIndex=scalarIndex+1;
            outputNames{scalarIndex,1}=sprintf('%s_phase%d',rec.variable_name,ph); %#ok<AGROW>
        end
        refs=strsplit(char(match.reference_bus_ports),';');
        paths=cell(numel(refs),1);
        for j=1:numel(refs)
            tok=regexp(strtrim(refs{j}),'^(.+)\.(LConn1|RConn1|LConn2|RConn2)$','tokens','once');
            assert(~isempty(tok),'AEFC:SensorizedLinBusPortRef', ...
                'Cannot parse native bus-port reference %s',refs{j});
            variable=busPortCurrentVariable(tok{2});
            paths{j}=[model '/Grid/' tok{1} '/' variable '/series'];
        end
        k=i+numel(voltageRecords);
        outputMap(k)=struct('output_point_index',ioPointIndex, ...
            'output_scalar_start',first,'output_scalar_end',last, ...
            'sensor_id',rec.sensor_id,'sensor_type',ternary(rec.composite, ...
            'composite_current','branch_terminal_current'), ...
            'variable_name',rec.variable_name,'unit','A', ...
            'bus_section',rec.bus_section,'logical_bus','', ...
            'component',rec.component,'component_port',rec.component_port, ...
            'bus_port',rec.bus_port,'reference_bus_ports',match.reference_bus_ports, ...
            'reference_simscape_series_paths',{paths}, ...
            'phase_permutation',match.phase_permutation, ...
            'polarity_sign',match.polarity_sign,'converter_block',rec.converter_block);
    end
    ioPointIndex=ioPointIndex+1;
    ioBlockPaths{ioPointIndex,1}=[model '/AEFC_GENALL_MUX'];
    ioPortNumbers(ioPointIndex,1)=1;
    ioTypes{ioPointIndex,1}='output';
    info.measurement_scalar_output_count=scalarIndex;
    info.generator_speed_scalar_output_start=scalarIndex+1;
    speedNames=cell(10,1);
    for g=1:10
        scalarIndex=scalarIndex+1;
        speedNames{g}=sprintf('generator_speed_%02d',g);
        outputNames{scalarIndex,1}=speedNames{g};
    end
    info.generator_speed_scalar_output_end=scalarIndex;
    info.linearization_output_map=outputMap;
    info.generator_speed_output_names=speedNames;
    info.expected_sensor_scalar_output_count=399;
    info.expected_total_scalar_output_count=409;
    info.output_point_count=numel(ioBlockPaths)-4;
    info.expected_input_scalar_count=4;
    info.input_point_count=4;
    info.input_point_names=inputNames;
    info.output_scalar_name_count=numel(outputNames);

    % The snapshot is taken after sensor insertion, with the same clean
    % no-attack operating configuration. Local solver is disabled only for
    % this in-memory linearization pass.
    % The original plant uses a fixed-step discrete global solver because
    % its Simscape network is discretized by the local solver. Linearization
    % does not support that local-solver configuration. For this disposable
    % analysis copy, disable local solving and use the implicit global ode14x
    % solver at the same local sample time.
    info.local_solver_sample_time_before= ...
        safeget(solverBefore(1).block,'LocalSolverSampleTime');
    localStep=str2double(info.local_solver_sample_time_before);
    if ~isfinite(localStep)||localStep<=0
        try,localStep=double(slResolve(info.local_solver_sample_time_before,model));catch,end
    end
    assert(isnumeric(localStep)&&isscalar(localStep)&&isfinite(localStep)&&localStep>0, ...
        'AEFC:SensorizedLinLocalStep','Cannot resolve a positive Simscape local solver sample time');
    info.analysis_simscape_log_type_before=safeget(model,'SimscapeLogType');
    info.analysis_signal_logging_before=safeget(model,'SignalLogging');
    set_param(model,'SimscapeLogType','none','SignalLogging','off');
    set_param(model,'SolverType','Fixed-step','SolverName','ode14x', ...
        'FixedStep',num2str(localStep,17));
    info.analysis_global_solver_type=safeget(model,'SolverType');
    info.analysis_global_solver=safeget(model,'Solver');
    info.analysis_global_fixed_step=safeget(model,'FixedStep');
    info.analysis_simscape_log_type_after=safeget(model,'SimscapeLogType');
    info.analysis_signal_logging_after=safeget(model,'SignalLogging');
    % Force compilation/update after every solver and logging change. Re-read
    % all port handles and create fresh linearization I/Os only after this
    % update; otherwise linio may retain stale Sum-block port references.
    set_param(model,'SimulationCommand','update');
    assert(numel(ioBlockPaths)==138 && numel(ioPortNumbers)==138 && ...
        numel(ioTypes)==138,'AEFC:SensorizedLinIOCount', ...
        'Expected 4 inputs and 134 outputs (133 sensor points plus generator-speed mux).');
    ioPortDiagnostics=repmat(struct('block_path','','io_type','','port_number',0, ...
        'port_handle',-1,'available_port_count',0,'port_handle_valid',false), ...
        numel(ioBlockPaths),1);
    for k=1:numel(ioBlockPaths)
        ph=get_param(ioBlockPaths{k},'PortHandles');
        % linio always addresses the selected block OUTPUT port; Type='input'
        % means input perturbation at that output signal.
        portList=ph.Outport;
        pn=ioPortNumbers(k);
        valid=(pn>=1 && pn<=numel(portList) && isfinite(double(portList(pn))) && double(portList(pn))>0);
        ioPortDiagnostics(k)=struct('block_path',ioBlockPaths{k}, ...
            'io_type',ioTypes{k},'port_number',pn, ...
            'port_handle',double(portList(min(max(pn,1),numel(portList)))), ...
            'available_port_count',numel(portList),'port_handle_valid',valid);
        assert(valid,'AEFC:SensorizedLinIOPortInvalid', ...
            'Linearization I/O output port %d on %s is invalid after model update (available output ports: %d).', ...
            pn,ioBlockPaths{k},numel(portList));
    end
    info.linearization_io_port_diagnostics=ioPortDiagnostics;
    info.linearization_io_refresh_after_model_update=true;
    io=linio(ioBlockPaths{1},ioPortNumbers(1),ioTypes{1});
    for k=2:numel(ioBlockPaths)
        io(k)=linio(ioBlockPaths{k},ioPortNumbers(k),ioTypes{k});
    end
    info.linearization_io_point_count=numel(io);
    % MATLAB R2024b requires block reduction to be enabled when BlockSub
    % substitutions are supplied to linearize. Keep discrete states enabled;
    % the downstream coordinate audit will reject any incomplete state map.
    linOpts=linearizeOptions('BlockReduction','on','IgnoreDiscreteStates','off');
    info.linearization_block_reduction='on';
    info.linearization_ignore_discrete_states='off';

    % The standard block-by-block perturbation can cross the real-domain
    % boundary of sqrt(u) when its operating-point input is close to zero.
    % Use the exact derivative 1/(2*sqrt(u)) for each native Sqrt block.
    sqrtBlocks=find_system(model,'LookUnderMasks','all','FollowLinks','on','Name','Sqrt');
    sqrtBlocks=sqrtBlocks(:);
    assert(~isempty(sqrtBlocks),'AEFC:NoSqrtBlocksFound', ...
        'Expected native AVR Sqrt blocks were not found.');
    sqrtDiagPath=fullfile(outDir,'sqrt_block_linearization_diagnostics_v1.jsonl');
    if exist(sqrtDiagPath,'file')==2,delete(sqrtDiagPath);end
    blocksub=repmat(struct('Name','','Value',struct('Specification','','Type','')), ...
        numel(sqrtBlocks),1);
    for k=1:numel(sqrtBlocks)
        blocksub(k).Name=char(sqrtBlocks{k});
        blocksub(k).Value=struct( ...
            'Specification','aefc_ieee39_sqrt_linearization_v1', ...
            'Type','Function', ...
            'ParameterNames',{{}}, ...
            'ParameterValues','');
    end
    info.sqrt_block_substitution_count=numel(blocksub);
    info.snapshot_time_s=4.90;
    info.snapshot_semantics='pre-fault native operating snapshot';
    info.sqrt_block_substitution_paths=sqrtBlocks;
    info.sqrt_block_input_topology=traceSqrtInputTopology(sqrtBlocks);
    info.sqrt_block_input_topology_count=numel(sqrtBlocks);
    info.sqrt_block_linearization='exact derivative d(sqrt(u))/du = 1/(2*sqrt(u)); only strictly positive finite operating-point inputs are accepted';
    info.sqrt_block_output_topology=traceSqrtOutputTopology(sqrtBlocks);
    info.sqrt_block_output_topology_count=numel(sqrtBlocks);
    % At t=4.90 s the ten AVR Sqrt inputs were zero. Search the native
    % trajectory, first before the scheduled fault and then after fault
    % clearance. No epsilon smoothing or altered plant equation is allowed.
    candidateTimes=[4.90 4.95 4.99 5.11 5.50 6.00 8.00 9.50];
    attempts=repmat(struct('time_s',NaN,'linearize_returned',false, ...
        'sqrt_record_count',0,'all_inputs_positive_finite',false, ...
        'minimum_sqrt_input',NaN,'maximum_exact_derivative',NaN, ...
        'error_id','','error_message',''),numel(candidateTimes),1);
    selectedTime=NaN; sqrtDiagnostics=struct([]);
    for candidateIndex=1:numel(candidateTimes)
        if exist(sqrtDiagPath,'file')==2,delete(sqrtDiagPath);end
        attempts(candidateIndex).time_s=candidateTimes(candidateIndex);
        try
            [candidateSys,candidateLinop,candidateLinfo]= ...
                linearize(model,io,candidateTimes(candidateIndex),blocksub,linOpts);
            attempts(candidateIndex).linearize_returned=true;
        catch candidateError
            attempts(candidateIndex).error_id=candidateError.identifier;
            attempts(candidateIndex).error_message=candidateError.message;
        end
        candidateDiagnostics=struct([]);
        if exist(sqrtDiagPath,'file')==2
            try,candidateDiagnostics=readJsonLines(sqrtDiagPath);catch,end
        end
        attempts(candidateIndex).sqrt_record_count=numel(candidateDiagnostics);
        candidateValid=numel(candidateDiagnostics)==numel(sqrtBlocks) && ...
            all(arrayfun(@(q)q.input_all_finite && q.input_all_positive && ...
                q.jacobian_valid && isfinite(str2double(q.gain_text)),candidateDiagnostics));
        attempts(candidateIndex).all_inputs_positive_finite=candidateValid;
        if ~isempty(candidateDiagnostics)
            attempts(candidateIndex).minimum_sqrt_input=min([candidateDiagnostics.input_min]);
            gains=cellfun(@str2double,{candidateDiagnostics.gain_text});
            attempts(candidateIndex).maximum_exact_derivative=max(gains);
        end
        if candidateValid && attempts(candidateIndex).linearize_returned
            selectedTime=candidateTimes(candidateIndex);
            sys=candidateSys; linop=candidateLinop; linfo=candidateLinfo;
            sqrtDiagnostics=candidateDiagnostics;
            break;
        end
    end
    info.sqrt_operating_point_candidate_times_s=candidateTimes;
    info.sqrt_operating_point_search_attempts=attempts;
    info.selected_operating_point_time_s=selectedTime;
    info.sqrt_block_linearization_diagnostics=sqrtDiagnostics;
    info.sqrt_block_linearization_count=numel(sqrtDiagnostics);
    info.sqrt_block_operating_points_all_positive= ...
        ~isempty(sqrtDiagnostics) && numel(sqrtDiagnostics)==numel(sqrtBlocks) && ...
        all(arrayfun(@(q)q.input_all_finite && q.input_all_positive && q.jacobian_valid, sqrtDiagnostics));
    assert(isfinite(selectedTime) && info.sqrt_block_operating_points_all_positive, ...
        'AEFC:NoRegularSqrtOperatingPoint', ...
        'No searched native trajectory snapshot produced ten strictly positive finite AVR Sqrt inputs; no state-space model is accepted.');
    [A,B,C,D]=ssdata(sys);
    info.linearization_success=true;
    info.linearization_method=sprintf(['linearize at native trajectory snapshot t=%.6g s with exact AVR Sqrt block Jacobians; ' ...
        'local solver disabled only in disposable analysis copy'],selectedTime);
    info.state_dimension=size(A,1);
    info.input_dimension=size(B,2);
    info.output_dimension=size(C,1);
    info.sample_time=sys.Ts;
    info.A_is_finite=all(isfinite(A(:)));
    info.B_is_finite=all(isfinite(B(:)));
    info.C_is_finite=all(isfinite(C(:)));
    info.D_is_finite=all(isfinite(D(:)));
    info.output_dimension_matches_sensor_map=(size(C,1)==numel(outputNames));
    info.input_dimension_matches_four_channel_shield=(size(B,2)==4);
    if info.output_dimension_matches_sensor_map
        sys.OutputName=outputNames;
    end
    if size(B,2)==4
        sys.InputName={'Pref_correction_1','Pref_correction_2', ...
            'Pref_correction_3','Pref_correction_4'};
    end
    info.state_names=cellVector(sys.StateName,size(A,1));
    info.state_paths=repmat({''},size(A,1),1);
    info.state_units=repmat({''},size(A,1),1);
    if isprop(sys,'StatePath'),info.state_paths=cellVector(sys.StatePath,size(A,1));end
    if isprop(sys,'StateUnit'),info.state_units=cellVector(sys.StateUnit,size(A,1));end
    opStates=[];try,opStates=linop.States;catch,end
    opRows=operatingPointStateRecords(opStates);
    info.operating_point_state_count=numel(opRows);
    info.operating_point_state_scalar_component_count=sum([opRows.ValueDimension]);
    info.state_dimension_matches_operating_point_state_count= ...
        size(A,1)==info.operating_point_state_scalar_component_count;
    stateMap=repmat(struct('coordinate_index',0,'state_name','', ...
        'state_path','','state_unit','','operating_point_block','', ...
        'operating_point_state_name','','operating_point_description','', ...
        'operating_point_sample_type','','operating_point_sample_time',-1, ...
        'operating_point_component_index',0,'operating_point_value_dimension',0, ...
        'state_identity_basis','UNMAPPED','native_xout_block_match_count',0, ...
        'native_xout_entry_name','','native_xout_component_count',0, ...
        'original_native_xout_block_match_count',0, ...
        'original_native_xout_entry_name','','original_native_xout_component_count',0, ...
        'coordinate_component_index',0,'coordinate_component_identity_mapped',false, ...
        'component_value_match_verified',false,'component_relative_error',-1, ...
        'original_native_component_value_match_verified',false, ...
        'original_native_component_relative_error',-1, ...
        'mapping_status','UNMAPPED'),size(A,1),1);
    for i=1:size(A,1)
        stateMap(i).coordinate_index=i;
        stateMap(i).state_name=info.state_names{i};
        stateMap(i).state_path=info.state_paths{i};
        stateMap(i).state_unit=info.state_units{i};
        [opIdx,opComponent,opBasis]=matchOperatingPointState(opRows, ...
            info.state_paths{i},info.state_names{i});
        stateMap(i).state_identity_basis=opBasis;
        if opIdx>0
            stateMap(i).operating_point_block=opRows(opIdx).Block;
            stateMap(i).operating_point_state_name=opRows(opIdx).StateName;
            stateMap(i).operating_point_description=opRows(opIdx).Description;
            stateMap(i).operating_point_sample_type=opRows(opIdx).SampleType;
            stateMap(i).operating_point_sample_time=opRows(opIdx).Ts;
            stateMap(i).operating_point_component_index=opComponent;
            stateMap(i).operating_point_value_dimension=opRows(opIdx).ValueDimension;
        end
        blockPath=stateMap(i).state_path;
        if isempty(blockPath),blockPath=stateMap(i).operating_point_block;end
        hits=matchDatasetPath(nativeStateRows,blockPath);
        if ~isempty(hits)
            stateMap(i).native_xout_block_match_count=numel(hits);
            stateMap(i).native_xout_entry_name=nativeStateRows(hits(1)).name;
            stateMap(i).native_xout_component_count=nativeStateRows(hits(1)).n_signal_components;
            if opIdx>0
                [ok,err]=compareOperatingPointComponent(opRows(opIdx), ...
                    opComponent,nativeStateRows(hits(1)));
                stateMap(i).component_value_match_verified=ok;
                stateMap(i).component_relative_error=err;
            end
        end
        originalHits=matchDatasetPath(originalRows,blockPath);
        if ~isempty(originalHits)
            stateMap(i).original_native_xout_block_match_count=numel(originalHits);
            stateMap(i).original_native_xout_entry_name=originalRows(originalHits(1)).name;
            stateMap(i).original_native_xout_component_count=originalRows(originalHits(1)).n_signal_components;
            if opIdx>0
                [ok,err]=compareOperatingPointComponent(opRows(opIdx), ...
                    opComponent,originalRows(originalHits(1)));
                stateMap(i).original_native_component_value_match_verified=ok;
                stateMap(i).original_native_component_relative_error=err;
            end
        end
        stateMap(i).coordinate_component_index=opComponent;
        % StateName/StatePath identify the native block and component. The
        % numerical value match is retained as a separate snapshot check.
        stateMap(i).coordinate_component_identity_mapped= ...
            opIdx>0 && ~isempty(blockPath) && opComponent>0 && ...
            opRows(opIdx).ValueDimension>0;
        if stateMap(i).coordinate_component_identity_mapped
            stateMap(i).mapping_status='NATIVE_BLOCK_AND_COMPONENT_IDENTITY_MAPPED';
        elseif opIdx>0 && ~isempty(blockPath) && ~isempty(originalHits)
            stateMap(i).mapping_status='NATIVE_BLOCK_PATH_MAPPED_COMPONENT_INDEX_UNRESOLVED';
        elseif opIdx>0 && ~isempty(blockPath)
            stateMap(i).mapping_status='OPERATING_POINT_BLOCK_ONLY';
        elseif ~isempty(blockPath)
            stateMap(i).mapping_status='STATEPATH_ONLY';
        end
    end
    info.state_coordinate_map=stateMap;
    info.coordinates_mapped_to_op_block=sum(arrayfun(@(q)~isempty(q.operating_point_block),stateMap));
    info.coordinates_mapped_to_native_xout=sum(arrayfun(@(q)q.native_xout_block_match_count>0,stateMap));
    info.coordinates_with_component_value_match=sum([stateMap.component_value_match_verified]);
    info.coordinates_with_original_native_xout_path_match=sum(arrayfun(@(q) ...
        q.original_native_xout_block_match_count>0,stateMap));
    info.coordinates_with_original_native_component_value_match=sum([ ...
        stateMap.original_native_component_value_match_verified]);
    info.coordinates_with_component_identity_map=sum([ ...
        stateMap.coordinate_component_identity_mapped]);
    info.max_sensorized_component_relative_error=max([stateMap.component_relative_error]);
    info.max_original_native_component_relative_error=max([ ...
        stateMap.original_native_component_relative_error]);
    info.state_coordinate_block_map_complete=info.coordinates_mapped_to_op_block==size(A,1);
    info.state_coordinate_native_xout_path_map_complete= ...
        info.coordinates_mapped_to_native_xout==size(A,1);
    info.state_coordinate_original_native_xout_path_map_complete= ...
        info.coordinates_with_original_native_xout_path_match==size(A,1);
    info.state_coordinate_component_identity_map_complete= ...
        info.coordinates_with_component_identity_map==size(A,1);
    info.state_coordinate_component_value_map_complete= ...
        info.coordinates_with_component_value_match==size(A,1);
    info.original_native_component_value_map_complete= ...
        info.coordinates_with_original_native_component_value_match==size(A,1);
    info.native_state_snapshot_equivalence_verified= ...
        info.original_native_component_value_map_complete;
    info.full_physical_state_alignment_verified=false;
    info.full_state_observability_verified=false;
    info.full_network_safety_certified=false;
    info.status='PARTIAL_SENSORIZED_LINEARIZATION_IO_OR_STATE_MAP';
    if ~(info.A_is_finite&&info.B_is_finite&&info.C_is_finite&&info.D_is_finite&& ...
            info.output_dimension_matches_sensor_map&&info.input_dimension_matches_four_channel_shield)
        info.status='PARTIAL_SENSORIZED_LINEARIZATION_IO_DIMENSION_OR_NUMERIC_MISMATCH';
    elseif ~(info.state_coordinate_block_map_complete&& ...
            info.state_coordinate_component_identity_map_complete&& ...
            info.state_dimension_matches_operating_point_state_count)
        info.status='PARTIAL_SENSORIZED_STATE_COORDINATE_MAP';
    else
        info.status='PASS_FULL_OPERATING_POINT_STATE_AND_133_SENSOR_OUTPUT_MAP';
    end
    matPath=fullfile(outDir,'sensorized_full_output_linearization_v1.mat');
    save(matPath,'A','B','C','D','sys','opRows','-v7.3');
    info.linearization_mat_file=strrep(matPath,[repo filesep],'');
    writejson(fullfile(outDir,'sensorized_full_output_state_mapping_v1.json'),info);
catch ME
    if exist('sqrtDiagPath','var') && exist(sqrtDiagPath,'file')==2
        try
            sqrtDiagnostics=readJsonLines(sqrtDiagPath);
            info.sqrt_block_linearization_diagnostics=sqrtDiagnostics;
            info.sqrt_block_linearization_count=numel(sqrtDiagnostics);
        catch
        end
    end
    info.status='SENSORIZED_LINEARIZATION_PROBE_FAILED';
    info.error_id=ME.identifier;
    info.error_message=ME.message;
    info.error_stack=ME.getReport('basic','hyperlinks','off');
    writejson(fullfile(outDir,'sensorized_full_output_state_mapping_v1.json'),info);
end
fprintf('IEEE39 sensorized linearization: %s; state dimension=%d; outputs=%d; mapped states=%d/%d; full safety=%d\n', ...
    info.status,getfielddef(info,'state_dimension',0), ...
    getfielddef(info,'output_dimension',0), ...
    getfielddef(info,'coordinates_mapped_to_op_block',0), ...
    getfielddef(info,'state_dimension',0),info.full_network_safety_certified);
end


function [gainPath,meta]=insertLinearizationInjectionGain(sumPath,k)
% Insert a unity-gain nonvirtual block in the existing correction branch.
% The resulting Gain output is a valid linio input-perturbation location.
ph=get_param(sumPath,'PortHandles');
assert(numel(ph.Inport)>=2,'AEFC:SensorizedLinInputPort', ...
    'Native injection sum %s lacks input port 2.',sumPath);
dstPort=ph.Inport(2);
lineHandle=get_param(dstPort,'Line');
assert(~isempty(lineHandle)&&all(double(lineHandle)~=-1), ...
    'AEFC:SensorizedLinInputLine','Native correction input of %s is not connected.',sumPath);
srcPort=get_param(lineHandle,'SrcPortHandle');
assert(isscalar(srcPort)&&double(srcPort)>0, ...
    'AEFC:SensorizedLinInputSource','Cannot resolve source port for %s input 2.',sumPath);
parent=get_param(sumPath,'Parent');
gainName=sprintf('AEFC_LINIO_INJ_%02d',k);
gainPath=[parent '/' gainName];
if getSimulinkBlockHandle(gainPath)>0, delete_block(gainPath); end
pos=get_param(sumPath,'Position');
gainPos=[max(10,pos(1)-90),pos(2)+5,max(50,pos(1)-50),pos(2)+25];
add_block('simulink/Math Operations/Gain',gainPath,'Gain','1', ...
    'Position',gainPos,'MakeNameUnique','off');
gph=get_param(gainPath,'PortHandles');
assert(numel(gph.Inport)==1&&numel(gph.Outport)==1, ...
    'AEFC:SensorizedLinGainPorts','Inserted unity-gain block has unexpected ports.');
% Delete only the selected source-to-Sum branch; preserve any other branches.
delete_line(parent,srcPort,dstPort);
add_line(parent,srcPort,gph.Inport(1),'autorouting','on');
add_line(parent,gph.Outport(1),dstPort,'autorouting','on');
meta=struct('sum_block',sumPath,'sum_input_port',2, ...
    'source_block',char(get_param(srcPort,'Parent')), ...
    'source_output_port',double(get_param(srcPort,'PortNumber')), ...
    'gain_block',gainPath,'gain_value',1,'gain_output_port',1);
end

function records=findSolverConfigurationBlocks(model)
% Simscape Solver Configuration blocks are not always exposed through
% MaskType/ReferenceBlock; match the actual block name and native path too.
blocks=find_system(model,'LookUnderMasks','all','FollowLinks','on');
records=struct('block',{},'UseLocalSolver',{});
seen={};
for k=1:numel(blocks)
    block=char(blocks{k});
    nm=safeget(block,'Name');
    mt=safeget(block,'MaskType');rb=safeget(block,'ReferenceBlock');
    isSolver=strcmpi(strtrim(nm),'Solver Configuration') || ...
        endsWith(lower(block),'/solver configuration') || ...
        contains(lower(mt),'solver configuration') || ...
        contains(lower(rb),'solver configuration');
    if isSolver && ~any(strcmp(seen,block))
        seen{end+1}=block; %#ok<AGROW>
        records(end+1)=struct('block',block, ...
            'UseLocalSolver',safeget(block,'UseLocalSolver')); %#ok<AGROW>
    end
end
% The original MathWorks IEEE39 plant has this exact physical-network block.
candidate=[model '/Grid/Solver Configuration'];
if isempty(records)
    try
        if getSimulinkBlockHandle(candidate)>0
            records=struct('block',candidate, ...
                'UseLocalSolver',safeget(candidate,'UseLocalSolver'));
        end
    catch
    end
end
end

function records=operatingPointStateRecords(states)
records=struct('Block',{},'StateName',{},'Description',{},'SampleType',{},'Ts',{},'Value',{},'ValueDimension',{});
for k=1:numel(states)
    v=getany(states(k),'x');
    if isnumeric(v),v=double(v(:));else,v=[];end
    records(end+1)=struct('Block',safechar(getany(states(k),'Block')), ...
        'StateName',safechar(getany(states(k),'StateName')), ...
        'Description',safechar(getany(states(k),'Description')), ...
        'SampleType',safechar(getany(states(k),'SampleType')), ...
        'Ts',doubleOrSentinel(getany(states(k),'Ts')), ...
        'Value',v,'ValueDimension',numel(v)); %#ok<AGROW>
end
end

function [idx,component,basis]=matchOperatingPointState(records,path,name)
idx=0;component=0;basis='UNMAPPED';
if isempty(records),return;end
p=relativeBlockPath(path);base=name;parsed=0;
tok=regexp(name,'^(.+)[(]([0-9]+)[)]$','tokens','once');
if ~isempty(tok),base=tok{1};parsed=str2double(tok{2});end
samePathIdx=[];exactIdx=[];
for k=1:numel(records)
    rp=relativeBlockPath(records(k).Block);
    samePath=~isempty(p)&&strcmp(rp,p);
    sameName=strcmp(records(k).StateName,name)||strcmp(records(k).StateName,base);
    if samePath,samePathIdx(end+1)=k;end %#ok<AGROW>
    if (samePath&&sameName) || (isempty(p)&&sameName)
        exactIdx(end+1)=k; %#ok<AGROW>
    end
end
if numel(exactIdx)==1
    idx=exactIdx(1);basis='BLOCK_PATH_AND_STATE_NAME';
elseif numel(exactIdx)>1
    return;
elseif numel(samePathIdx)==1
    idx=samePathIdx(1);basis='UNIQUE_BLOCK_PATH';
else
    nameIdx=[];
    for k=1:numel(records)
        if strcmp(records(k).StateName,name)||strcmp(records(k).StateName,base)
            nameIdx(end+1)=k; %#ok<AGROW>
        end
    end
    if numel(nameIdx)==1
        idx=nameIdx(1);basis='UNIQUE_STATE_NAME';
    else
        return;
    end
end
if idx>0
    if parsed>0,component=parsed;
    elseif records(idx).ValueDimension==1,component=1;end
end
end

function [ok,err]=compareOperatingPointComponent(op,component,xout)
ok=false;err=-1;
if component<1||isempty(op.Value)||isempty(xout.final_values),return;end
if numel(op.Value)==1
    a=op.Value(1);
elseif component<=numel(op.Value)
    a=op.Value(component);
else
    return;
end
if component<=numel(xout.final_values)
    b=xout.final_values(component);
    err=abs(a-b)/max([abs(a),abs(b),1e-12]);
    ok=isfinite(err)&&err<=1e-5;
end
end

function records=datasetStateRecords(ds,model)
records=struct('name',{},'blockpath',{},'relative_path',{}, ...
    'n_samples',{},'n_signal_components',{},'final_values',{});
for k=1:ds.numElements
    el=ds.getElement(k);nm='';bp='';t=[];v=[];
    try,nm=char(el.Name);catch,end
    try,bp=char(el.BlockPath.getBlock(1));catch,end
    try,t=double(el.Values.Time(:));v=el.Values.Data;catch,end
    nSamples=numel(t);nComp=0;final=[];
    if isnumeric(v)&&nSamples>0&&size(v,1)==nSamples
        vv=reshape(v,nSamples,[]);nComp=size(vv,2);final=double(vv(end,:));
    end
    records(end+1)=struct('name',nm,'blockpath',bp, ...
        'relative_path',relativeBlockPath(bp),'n_samples',nSamples, ...
        'n_signal_components',nComp,'final_values',final); %#ok<AGROW>
end
end

function idx=matchDatasetPath(records,path)
idx=[];p=relativeBlockPath(path);if isempty(p),return;end
for k=1:numel(records)
    if strcmp(records(k).relative_path,p),idx(end+1)=k;end %#ok<AGROW>
end
end

function p=relativeBlockPath(p)
p=char(p);if isempty(p),return;end
parts=strsplit(p,'/');if numel(parts)>1,p=strjoin(parts(2:end),'/');end
end

function c=cellVector(v,n)
if isempty(v),c=repmat({''},n,1);
elseif ischar(v),c={v};
elseif isstring(v),c=cellstr(v(:));
elseif iscell(v),c=cellfun(@char,v(:),'UniformOutput',false);
else,c=repmat({''},n,1);end
if numel(c)<n,c(end+1:n)={''};elseif numel(c)>n,c=c(1:n);end
end

function variable=busPortCurrentVariable(label)
switch char(label)
 case 'LConn1',variable='I1';
 case 'RConn1',variable='I2';
 case 'LConn2',variable='I3';
 case 'RConn2',variable='I4';
 otherwise,error('AEFC:SensorizedLinBusPortVariable','Unsupported busbar port %s',char(label));
end
end

function v=doubleOrSentinel(x)
v=-1;try,if ~isempty(x),v=double(x);v=v(1);end;catch,end
end

function v=safeget(b,p)
try,v=get_param(b,p);if isstring(v),v=char(v);end;catch,v='';end
end

function v=getany(s,n)
v=[];try,if isstruct(s)&&isfield(s,n),v=s.(n);elseif isobject(s)&&isprop(s,n),v=s.(n);end;catch,end
end

function c=safechar(x)
c='';try,if ischar(x),c=x;elseif isstring(x),c=char(x);else,c=char(x);end;catch,end
end

function s=ternary(c,a,b)
if c,s=a;else,s=b;end
end

function v=getfielddef(s,n,d)
if isfield(s,n),v=s.(n);else,v=d;end
end


function records=traceSqrtOutputTopology(blocks)
% Record direct destinations of each native AVR Sqrt output. This is a
% structural diagnostic only; it does not imply that the block is removable.
records=repmat(struct('block','','output_port',1,'destinations',[]),numel(blocks),1);
for k=1:numel(blocks)
    blockPath=char(blocks{k});
    ph=get_param(blockPath,'PortHandles');
    destinations=struct('block','','block_type','','mask_type','', ...
        'reference_block','','input_port',0);
    if isempty(ph.Outport) || numel(ph.Outport)<1
        records(k).block=blockPath; records(k).destinations=destinations([]); continue;
    end
    lineHandle=get_param(ph.Outport(1),'Line');
    if isempty(lineHandle) || all(double(lineHandle)==-1)
        records(k).block=blockPath; records(k).destinations=destinations([]); continue;
    end
    dstPorts=get_param(lineHandle,'DstPortHandle');
    dstPorts=dstPorts(:);
    for j=1:numel(dstPorts)
        if ~isfinite(double(dstPorts(j))) || double(dstPorts(j))<=0, continue; end
        dstBlock=char(get_param(dstPorts(j),'Parent'));
        q=struct('block',dstBlock,'block_type',safeget(dstBlock,'BlockType'), ...
            'mask_type',safeget(dstBlock,'MaskType'), ...
            'reference_block',safeget(dstBlock,'ReferenceBlock'), ...
            'input_port',double(get_param(dstPorts(j),'PortNumber')));
        destinations(end+1)=q; %#ok<AGROW>
    end
    records(k).block=blockPath;
    records(k).destinations=destinations(2:end);
end
end

function rows=traceSqrtInputTopology(blocks)
rows=cell(numel(blocks),1);
for k=1:numel(blocks)
    block=char(blocks{k});
    ph=get_param(block,'PortHandles');
    inputs=cell(numel(ph.Inport),1);
    for p=1:numel(ph.Inport)
        inputs{p}=traceSignalSource(ph.Inport(p),2);
    end
    rows{k}=struct('block',block, ...
        'block_type',safeget(block,'BlockType'), ...
        'mask_type',safeget(block,'MaskType'), ...
        'reference_block',safeget(block,'ReferenceBlock'), ...
        'operator',safeget(block,'Operator'), ...
        'function',safeget(block,'Function'), ...
        'output_signal_type',safeget(block,'OutputSignalType'), ...
        'input_count',numel(ph.Inport),'input_sources',{inputs});
end
end

function node=traceSignalSource(portHandle,depth)
node=struct('connected',false,'line_name','','source_block','', ...
    'source_block_type','','source_block_name','','source_mask_type','', ...
    'source_reference_block','','source_operator','','source_function','', ...
    'source_gain','','source_value','','source_inputs','','source_goto_tag','', ...
    'upstream_inputs',{{}},'error_identifier','','error_message','');
try
    line=get_param(portHandle,'Line');
    if isempty(line)||all(line==-1),return;end
    node.line_name=safeget(line,'Name');
    src=get_param(line,'SrcBlockHandle');
    if isempty(src)||all(src==-1),return;end
    src=src(1);srcPath=getfullname(src);
    node.connected=true;
    node.source_block=srcPath;
    node.source_block_type=safeget(srcPath,'BlockType');
    node.source_block_name=safeget(srcPath,'Name');
    node.source_mask_type=safeget(srcPath,'MaskType');
    node.source_reference_block=safeget(srcPath,'ReferenceBlock');
    node.source_operator=safeget(srcPath,'Operator');
    node.source_function=safeget(srcPath,'Function');
    node.source_gain=safeget(srcPath,'Gain');
    node.source_value=safeget(srcPath,'Value');
    node.source_inputs=safeget(srcPath,'Inputs');
    node.source_goto_tag=safeget(srcPath,'GotoTag');
    if depth>0
        srcPorts=get_param(srcPath,'PortHandles');
        if isfield(srcPorts,'Inport')&&~isempty(srcPorts.Inport)
            children=cell(numel(srcPorts.Inport),1);
            for q=1:numel(srcPorts.Inport)
                children{q}=traceSignalSource(srcPorts.Inport(q),depth-1);
            end
            node.upstream_inputs=children;
        end
    end
catch ME
    node.error_identifier=ME.identifier;
    node.error_message=ME.message;
end
end

function records=readJsonLines(path)
records=struct([]);
if exist(path,'file')~=2,return;end
raw=strtrim(fileread(path));
if isempty(raw),return;end
rows=regexp(raw,'\r?\n','split');
for k=1:numel(rows)
    if isempty(strtrim(rows{k})),continue;end
    q=jsondecode(rows{k});
    if isempty(records),records=q;else,records(end+1)=q;end %#ok<AGROW>
end
end

function writejson(path,obj)
fid=fopen(path,'w');assert(fid>0,'AEFC:SensorizedLinIO','Cannot write %s',path);
c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fwrite(fid,jsonencode(obj,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');
end
