function aefc_ieee39_local_observability_probe_v10
% Local linearized observability comparison using four actuator correction inputs,
% 10 generator-speed taps, and all 30 native generator measurement outputs.
% This is diagnostic evidence only: no nonlinear DAE, bounded-error observer,
% global state coverage, or intersample certificate is claimed.
repo=pwd;res=fullfile(repo,'results','ieee39_safety_mapping');
if ~exist(res,'dir'),mkdir(res);end
info=struct('model','IEEE39BusSystem_AEFCUnpriv', ...
 'online_measurement_channels',4,'linearization_actuation_inputs',4,'offline_speed_outputs',10, ...
 'native_generator_measurement_outputs',30,'full_network_observer_verified',false, ...
 'index_one_DAE_validated',false,'bounded_nonlinear_model_residual_verified',false, ...
 'guaranteed_intersample_tube',false,'status','NOT_STARTED');
try
 model='IEEE39BusSystem_AEFCUnpriv';
 fp=fullfile(repo,'results','ieee39_r2024b',[model '.slx']);
 if exist(fp,'file')~=2,aefc_ieee39_build_unprivileged;end
 load_system(fp);
 map=jsondecode(fileread(fullfile(repo,'results','ieee39_r2024b','interface_mapping.json')));
 info.online_observation_generator_keys=map.observation_generator_keys;
 info.solver=get_param(model,'Solver');
 info.load_initial_state_before=get_param(model,'LoadInitialState');
 set_param(model,'LoadInitialState','off');
 info.load_initial_state_after=get_param(model,'LoadInitialState');
 info.scd_license=license('test','Simulink_Control_Design');
 if ~info.scd_license
  info.status='NO_SIMULINK_CONTROL_DESIGN_LICENSE';
 else
  ctrl=[model '/AEFC_NATIVE_CONTROLLER'];
  ctrlPH=get_param(ctrl,'PortHandles');
  assert(numel(ctrlPH.Outport)==2,'AEFC:V10ControllerPorts','Expected native controller action and diagnostic outputs');
  % Cut the controller's four-dimensional correction output and treat it as
  % an exogenous actuator-side plant input. The previous cut at controller
  % input 1 did not represent an open-loop actuator-input observability test.
  io(1)=linio(ctrl,1,'output');
  io(2)=linio([model '/AEFC_OBS_MUX'],1,'output');
  io(3)=linio([model '/AEFC_GENALL_MUX'],1,'output');
  roleNames={'rotor_speed','terminal_voltage','rotor_electrical_angle'};
  generatorPaths={'Gen1@Bus39','Gen2@Bus31','Gen3@Bus32','Gen4@Bus33','Gen5@Bus34', ...
   'Gen6@Bus35','Gen7@Bus36','Gen8@Bus37','Gen9@Bus38','Gen10@Bus30'};
  outputMap=repmat(struct('index',0,'generator_path','','role','','source_block_path',''),30,1);
  oi=0;
  for g=1:10
   gp=[model '/Generators/' generatorPaths{g}];
   bc=[gp '/Bus Creator'];ph=get_param(bc,'PortHandles');
   assert(numel(ph.Inport)==3,'AEFC:V10BusInputs','Expected three generator Bus Creator inputs');
   for k=1:3
    lh=get_param(ph.Inport(k),'Line');
    assert(lh>0,'AEFC:V10MissingLine','Missing generator signal line');
    sh=get_param(lh,'SrcBlockHandle');sp=getfullname(sh);
    oi=oi+1;
    io(3+oi)=linio(sp,1,'output');
    outputMap(oi)=struct('index',oi,'generator_path',generatorPaths{g}, ...
     'role',roleNames{k},'source_block_path',sp);
   end
  end
  times=[0.10,0.35];
  attempts=cell(2,1);
  for tix=1:numel(times)
   e=struct('time_s',times(tix),'status','NOT_RUN','error_id','','error_message','', ...
    'state_dimension',0,'input_dimension',0,'output_dimension',0, ...
    'finite_linearization',false,'state_names',{{}},'output_names',{{}}, ...
    'channel_groups',{{}});
   try
    ss=linearize(model,io,times(tix));
    [A,B,C,D]=ssdata(ss);
    e.state_dimension=size(A,1);e.input_dimension=size(B,2);e.output_dimension=size(C,1);
    try,e.state_names=cellstr(ss.StateName);catch,e.state_names={};end
    try,e.output_names=cellstr(ss.OutputName);catch,e.output_names={};end
    e.finite_linearization=all(isfinite(A),'all')&&all(isfinite(B),'all')&&all(isfinite(C),'all');
    if ~e.finite_linearization || e.input_dimension~=4 || e.output_dimension~=44
     e.status='FAILED_DIMENSION_OR_FINITE_CHECK';
    else
     groups={struct('name','current_4_online_speed','rows',1:4), ...
      struct('name','all_10_generator_speed','rows',5:14), ...
      struct('name','all_30_generator_outputs','rows',15:44)};
     groupRows=cell(3,1);
     for gi=1:numel(groups)
      Cg=C(groups{gi}.rows,:);
      groupRows{gi}=observabilityMetrics(A,Cg,groups{gi}.name);
     end
     e.channel_groups=groupRows;e.status='LOCAL_LINEARIZED_DIAGNOSTIC_ONLY';
     save(fullfile(res,sprintf('native_local_observability_v10_t%02d.mat',tix)), ...
      'A','B','C','D','outputMap','-v7.3');
    end
   catch ME
    e.status='NATIVE_LINEARIZATION_FAILED';e.error_id=ME.identifier;e.error_message=ME.message;
   end
   attempts{tix}=e;
  end
  info.attempts=attempts;
  info.state_dimension_varies_across_operating_points=(attempts{1}.state_dimension~=attempts{2}.state_dimension);
  info.state_dimension_interpretation='Linearization state count is operating-point dependent and includes Simulink/Simscape realization states; it is not a count of independent physical DAE state variables.';
  info.output_map=outputMap;
  info.input_definition='AEFC_NATIVE_CONTROLLER output port 1: four-dimensional native shield correction action; linearization input cut at actuator-side correction output';
  info.output_definition='AEFC_OBS_MUX (4 current online speed channels), AEFC_GENALL_MUX (10 speed channels), then 30 native generator Bus Creator source-line outputs (10 speeds, 10 terminal voltages, 10 rotor electrical angles)';
  info.status='DIAGNOSTIC_ATTEMPTS_COMPLETED';
 end
catch ME
 info.status='DIAGNOSTIC_SETUP_FAILED';info.error_id=ME.identifier;info.error_message=ME.message;
end
out=fullfile(res,'native_local_observability_probe_v10.json');
fid=fopen(out,'w');assert(fid>0,'AEFC:V10Output','Cannot write observability report');
fwrite(fid,jsonencode(info,'PrettyPrint',true));fwrite(fid,sprintf('\n'));fclose(fid);
try,close_system('IEEE39BusSystem_AEFCUnpriv',0);catch,end
fprintf('IEEE39 local observability V10: %s; diagnostic only, full-state certificate=false.\\n',info.status);
end

function row=observabilityMetrics(A,C,name)
n=size(A,1);
O=obsv(A,C);
sv=svd(O,'econ');
tolMachine=max(size(O))*eps(max(sv));
colNorm=sqrt(sum(O.^2,1));
On=O./max(colNorm,realmin);
svn=svd(On,'econ');
tolNorm=max(size(On))*eps(max(svn));
row=struct('name',name,'output_count',size(C,1),'state_dimension',n, ...
 'observability_matrix_rows',size(O,1),'observability_matrix_columns',size(O,2), ...
 'raw_rank_machine_tolerance',sum(sv>tolMachine), ...
 'raw_rank_relative_1e_8',sum(sv>max(sv)*1e-8), ...
 'raw_rank_relative_1e_10',sum(sv>max(sv)*1e-10), ...
 'raw_rank_relative_1e_12',sum(sv>max(sv)*1e-12), ...
 'raw_sigma_max',max(sv),'raw_sigma_min',min(sv), ...
 'raw_relative_sigma_min',min(sv)/max(max(sv),realmin), ...
 'column_normalized_rank_machine_tolerance',sum(svn>tolNorm), ...
 'column_normalized_rank_relative_1e_8',sum(svn>max(svn)*1e-8), ...
 'column_normalized_rank_relative_1e_10',sum(svn>max(svn)*1e-10), ...
 'column_normalized_rank_relative_1e_12',sum(svn>max(svn)*1e-12), ...
 'column_normalized_sigma_max',max(svn),'column_normalized_sigma_min',min(svn), ...
 'column_normalized_relative_sigma_min',min(svn)/max(max(svn),realmin), ...
 'full_state_observable_under_any_claimed_certificate',false);
end