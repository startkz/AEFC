function aefc_ieee39_sqrt_input_trace_probe_v1
% Capture the actual native Simulink signals feeding all ten AVR Sqrt blocks.
% This is a logging-only diagnostic: no plant equations, parameters, solver
% settings, or controller/attack logic are changed.
repo=pwd;outDir=fullfile(repo,'results','ieee39_sqrt_input_trace_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
model='IEEE39BusSystem_AEFCStress'; % created by aefc_ieee39_build_stress, not the unprivileged base model named in the generic config.
modelPath=fullfile(repo,'results','ieee39_r2024b',[model '.slx']);
if exist(modelPath,'file')~=2,aefc_ieee39_build_stress;end
load_system(modelPath);
cleanup=onCleanup(@()closeModel(model)); %#ok<NASGU>
ctrl=[model '/AEFC_NATIVE_CONTROLLER'];
harness=[model '/AEFC_NATIVE_ATTACK_SOURCE'];
set_param(ctrl,'MethodCode','8','ExploratoryMode','false');
set_param(harness,'ScenarioCode','1','Seed','80','AttackScale','1','StressAmplitude','0');
try,set_param(model,'FastRestart','off');catch ME,rethrow(ME);end
blocks=find_system(model,'LookUnderMasks','all','FollowLinks','on','Name','Sqrt');
blocks=blocks(:);
assert(numel(blocks)==10,'AEFC:SqrtTraceBlockCount','Expected ten native AVR Sqrt blocks, found %d.',numel(blocks));
names=cell(numel(blocks),1);sources=cell(numel(blocks),1);sourcePorts=zeros(numel(blocks),1);
for k=1:numel(blocks)
    ph=get_param(blocks{k},'PortHandles');
    assert(numel(ph.Inport)==1,'AEFC:SqrtTraceInputCount','Expected one input on %s.',blocks{k});
    line=get_param(ph.Inport(1),'Line');
    assert(~isempty(line)&&all(double(line)~=-1),'AEFC:SqrtTraceUnconnected','Sqrt input is unconnected: %s',blocks{k});
    srcPort=get_param(line,'SrcPortHandle');
    assert(isscalar(srcPort)&&double(srcPort)>0,'AEFC:SqrtTraceSource','Cannot resolve Sqrt input source: %s',blocks{k});
    names{k}=sprintf('AEFC_SQRT_INPUT_%02d',k);
    sources{k}=char(get_param(srcPort,'Parent'));
    sourcePorts(k)=double(get_param(srcPort,'PortNumber'));
    set_param(srcPort,'DataLogging','on','DataLoggingNameMode','Custom','DataLoggingName',names{k});
end
set_param(model,'SignalLogging','on','SignalLoggingName','logsout','SimscapeLogType','none');
candidateTimes=[4.90 4.95 4.99 5.11 5.50 6.00 8.00 9.50];
in=Simulink.SimulationInput(model);
in=in.setBlockParameter(ctrl,'MethodCode','8');
in=in.setBlockParameter(ctrl,'ExploratoryMode','false');
in=in.setBlockParameter(harness,'ScenarioCode','1');
in=in.setBlockParameter(harness,'Seed','80');
in=in.setBlockParameter(harness,'AttackScale','1');
in=in.setBlockParameter(harness,'StressAmplitude','0');
in=in.setModelParameter('StopTime','9.50','ReturnWorkspaceOutputs','on', ...
    'SignalLogging','on','SignalLoggingName','logsout','SimscapeLogType','none');
out=sim(in);
logs=[];try,logs=out.get('logsout');catch,end
assert(isa(logs,'Simulink.SimulationData.Dataset'),'AEFC:SqrtTraceLogsout','Missing logsout dataset.');
summary=repmat(struct('block','','signal_name','','source_block','','source_port',0, ...
    'sample_count',0,'signal_width',0,'all_finite',false,'all_real',false, ...
    'positive_real_samples',0,'zero_real_samples',0,'negative_real_samples',0, ...
    'nonzero_complex_samples',0,'min_real',NaN,'max_real',NaN,'min_abs',NaN,'max_abs',NaN),numel(blocks),1);
candidateRows=struct('block','','signal_name','','candidate_time_s',0,'sample_time_s',0, ...
    'value_real',0,'value_imag',0,'value_abs',0,'strictly_positive_real',false, ...
    'nonzero_complex_off_branch_cut',false,'regular_sqrt_domain',false);
for k=1:numel(blocks)
    sig=logs.getElement(names{k});
    ts=sig.Values;
    t=double(ts.Time(:));v=double(ts.Data);
    if isvector(v),v=v(:);else,v=reshape(v,numel(t),[]);end
    finiteMask=isfinite(real(v))&isfinite(imag(v));
    realMask=abs(imag(v))<=1e-12;
    posMask=real(v)>1e-12 & realMask;
    zeroMask=abs(v)<=1e-12;
    negMask=real(v)<-1e-12 & realMask;
    complexMask=abs(imag(v))>1e-12 & abs(v)>1e-12;
    summary(k)=struct('block',char(blocks{k}),'signal_name',names{k}, ...
        'source_block',sources{k},'source_port',sourcePorts(k), ...
        'sample_count',numel(t),'signal_width',size(v,2), ...
        'all_finite',all(finiteMask(:)),'all_real',all(realMask(:)), ...
        'positive_real_samples',sum(posMask(:)),'zero_real_samples',sum(zeroMask(:)), ...
        'negative_real_samples',sum(negMask(:)),'nonzero_complex_samples',sum(complexMask(:)), ...
        'min_real',min(real(v(:))),'max_real',max(real(v(:))), ...
        'min_abs',min(abs(v(:))),'max_abs',max(abs(v(:))));
    for j=1:numel(candidateTimes)
        tc=candidateTimes(j);
        vc=interp1(t,v,tc,'linear','extrap');
        vc=vc(:);
        for q=1:numel(vc)
            isReal=abs(imag(vc(q)))<=1e-12;
            positive=isReal && real(vc(q))>1e-12;
            complexRegular=abs(imag(vc(q)))>1e-12 && abs(vc(q))>1e-12;
            regular=positive||complexRegular;
            candidateRows(end+1)=struct('block',char(blocks{k}),'signal_name',names{k}, ...
                'candidate_time_s',tc,'sample_time_s',t(find(abs(t-tc)==min(abs(t-tc)),1)), ...
                'value_real',real(vc(q)),'value_imag',imag(vc(q)),'value_abs',abs(vc(q)), ...
                'strictly_positive_real',logical(positive), ...
                'nonzero_complex_off_branch_cut',logical(complexRegular), ...
                'regular_sqrt_domain',logical(regular)); %#ok<AGROW>
        end
    end
end
candidateRows=candidateRows(2:end);
summaryTable=struct2table(summary);
candidateTable=struct2table(candidateRows);
writetable(summaryTable,fullfile(outDir,'sqrt_input_signal_summary.csv'));
writetable(candidateTable,fullfile(outDir,'sqrt_input_candidate_samples.csv'));
save(fullfile(outDir,'sqrt_input_trace_logsout.mat'),'logs','candidateTimes','blocks','names','sources','sourcePorts','-v7.3');
allCandidateTimes=candidateTimes;
candidateStatus=repmat(struct('time_s',0,'positive_real_blocks',0, ...
    'complex_regular_blocks',0,'regular_domain_blocks',0,'all_ten_regular',false),numel(candidateTimes),1);
for j=1:numel(candidateTimes)
    q=candidateTable(candidateTable.candidate_time_s==candidateTimes(j),:);
    positiveBlocks=sum(q.strictly_positive_real);
    complexBlocks=sum(q.nonzero_complex_off_branch_cut);
    regularBlocks=sum(q.regular_sqrt_domain);
    candidateStatus(j)=struct('time_s',candidateTimes(j), ...
        'positive_real_blocks',positiveBlocks,'complex_regular_blocks',complexBlocks, ...
        'regular_domain_blocks',regularBlocks,'all_ten_regular',regularBlocks==10);
end
valid=find([candidateStatus.all_ten_regular],1);
if isempty(valid),selectedTime=NaN;status='NO_COMMON_REGULAR_SQRT_OPERATING_POINT';
else,selectedTime=candidateStatus(valid).time_s;status='COMMON_REGULAR_SQRT_OPERATING_POINT_FOUND';end
report=struct('status',status,'model',model,'source_commit',gitHead(), ...
    'simulation_stop_time_s',9.5,'native_solver_configuration_preserved',true, ...
    'plant_parameters_changed',false,'controller_method_code',8, ...
    'controller_exploratory_mode',false,'attack_scenario_code',1, ...
    'synthetic_attack_amplitude',0,'sqrt_block_count',numel(blocks), ...
    'logged_signal_count',numel(names),'candidate_times_s',allCandidateTimes, ...
    'candidate_status',candidateStatus,'selected_common_regular_time_s',selectedTime, ...
    'complex_branch_rule','A complex input is considered locally regular only when finite, nonzero, and away from the negative-real branch cut; zero and negative-real inputs are not accepted.', ...
    'interpretation','Signal logging only. This report identifies whether the native trajectory provides a common regular operating point for exact Sqrt block Jacobians; it does not itself produce a linearized model or a full-state safety certificate.');
writeJson(fullfile(outDir,'sqrt_input_trace_report.json'),report);
fprintf('Sqrt trace probe: %s; 10 blocks; selected time %.6g s.\n',status,selectedTime);
end

function s=gitHead()
[s,~]=system('git rev-parse HEAD'); %#ok<ASGLU>
[~,s]=system('git rev-parse HEAD');s=strtrim(s);
end
function writeJson(path,obj)
fid=fopen(path,'w');assert(fid>0);c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fwrite(fid,jsonencode(obj,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');
end
function closeModel(model)
try,set_param(model,'FastRestart','off');catch,end
try,close_system(model,0);catch,end
end
