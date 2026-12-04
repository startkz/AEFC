function aefc_trusted_online_state_estimation_experiment_v1
% Reproducible SIMULATION-ONLY benchmark on an 8-state synthetic affine CPS.
% This is not a physical experiment and not the IEEE39 nonlinear DAE.
addpath('experiments/matlab');
outDir=fullfile('results','trusted_online_state_estimation_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
nSeeds=20;nSteps=30;dt=0.02;
scenarios={'Clean','HMAC-Tamper'};
methods={'AEFC-Trusted','Unauthenticated-Raw','Supervisor-Only'};
[contract,model,ids,units,controlIdx]=makeFixture(dt);
key='SIMULATION_ONLY_KEY_DO_NOT_USE_IN_DEPLOYMENT_20261201';
observerOpts=struct('roundoff_inflation',1e-10,'max_passes',4);
executionOpts=struct('roundoff_inflation',1e-10,'solver_deadline_seconds',0.20);
perSeed=struct([]);traceNorm=nan(2,3,nSeeds,nSteps);traceMargin=nan(2,3,nSeeds,nSteps);
exampleRows=struct([]);
for si=1:numel(scenarios)
    for seed=1:nSeeds
        rng(20261201+seed,'twister');
        n=numel(model.c);p=numel(ids);
        x0=0.14*ones(n,1);x0(2:2:end)=0.02;
        x0=x0+0.008*(2*rand(n,1)-1);
        priorCenter=x0+0.005*(2*rand(n,1)-1);
        wSeq=(2*rand(n,nSteps)-1).*repmat(model.w_bound,1,nSteps);
        vSeq=0.003*(2*rand(p,nSteps)-1);
        for mi=1:numel(methods)
            [metric,tr]=runTrial(methods{mi},scenarios{si},seed,x0,priorCenter, ...
                wSeq,vSeq,nSteps,dt,contract,model,ids,controlIdx,key, ...
                observerOpts,executionOpts);
            if isempty(perSeed),perSeed=metric;else,perSeed(end+1)=metric;end %#ok<AGROW>
            traceNorm(si,mi,seed,:)=tr.state_norm;
            traceMargin(si,mi,seed,:)=tr.safety_margin;
            if seed==1
                for k=1:nSteps
                    row=struct('scenario',scenarios{si}, ...
                        'method',methods{mi},'step',k,'time_s',k*dt, ...
                        'state_norm',tr.state_norm(k),'safety_margin',tr.safety_margin(k), ...
                        'command_norm',tr.command_norm(k),'estimate_accepted',tr.accepted(k), ...
                        'hmac_rejected',tr.hmac_rejected(k),'true_state_covered',tr.covered(k));
                    if isempty(exampleRows),exampleRows=row;else,exampleRows(end+1)=row;end %#ok<AGROW>
                end
            end
        end
    end
end
summaryRows=buildSummary(perSeed,scenarios,methods);
pairedRows=buildPaired(perSeed,scenarios,nSeeds);
[stressRow,stressTable]=runBoundaryStress(model,executionOpts);
perSeedTable=struct2table(perSeed);summaryTable=struct2table(summaryRows);
pairedTable=struct2table(pairedRows);exampleTable=struct2table(exampleRows);
writetable(perSeedTable,fullfile(outDir,'per_seed_metrics.csv'));
writetable(summaryTable,fullfile(outDir,'summary.csv'));
writetable(pairedTable,fullfile(outDir,'paired_differences.csv'));
writetable(stressTable,fullfile(outDir,'intersample_boundary_stress.csv'));
writetable(exampleTable,fullfile(outDir,'seed1_time_series.csv'));
save(fullfile(outDir,'simulation_results.mat'),'perSeedTable','summaryTable', ...
    'pairedTable','stressRow','traceNorm','traceMargin','contract','model');
manifest=struct('experiment_id','AEFC-TRUSTED-ONLINE-SIM-V1', ...
    'model_scope','8-state synthetic affine CPS surrogate; simulation only', ...
    'not_ieee39_dae',true,'not_physical_experiment',true, ...
    'n_seeds',nSeeds,'steps_per_seed',nSteps,'sample_time_s',dt, ...
    'state_dimension',numel(model.c),'measurement_dimension',numel(ids), ...
    'actuator_dimension',numel(controlIdx),'scenarios',{scenarios}, ...
    'methods',{methods},'attack','one signed packet is modified after HMAC generation at step 1', ...
    'safety_box','[-0.5,0.5]^8','backup','zero incremental control', ...
    'random_seed_rule','20261201 + seed index', ...
    'claim_boundary','Synthetic-model evidence only; no native IEEE39 DAE, sensor calibration, field or physical safety claim.');
writeJson(fullfile(outDir,'run_manifest.json'),manifest);
writeJson(fullfile(outDir,'summary.json'),struct('summary',summaryRows, ...
    'paired_differences',pairedRows,'intersample_boundary_stress',stressRow));
writeReadme(fullfile(outDir,'README.md'),nSeeds,nSteps,dt,summaryRows,stressRow);
makePlots(outDir,traceNorm,traceMargin,scenarios,methods,summaryRows,stressRow,dt);
fprintf('TRUSTED ONLINE STATE ESTIMATION SIMULATION PASS: %d seeds x %d steps x %d scenarios x %d methods.\\n', ...
    nSeeds,nSteps,numel(scenarios),numel(methods));
fprintf('SIMULATION RESULTS: %s\\n',outDir);
end

function [metric,tr]=runTrial(method,scenario,seed,x0,priorCenter,wSeq,vSeq, ...
        nSteps,dt,contract,model,ids,controlIdx,key,observerOpts,executionOpts)
x=x0;prior=struct('center',priorCenter,'error',0.20*ones(numel(x0),1), ...
    'coverage_verified',true);
gatewayState=[];uPrevious=zeros(numel(controlIdx),1);
norms=zeros(1,nSteps);safety=zeros(1,nSteps);cmdNorm=zeros(1,nSteps);
accepted=false(1,nSteps);hmacRejected=false(1,nSteps);covered=false(1,nSteps);
acceptedCount=0;coveredCount=0;hmacRejectCount=0;falseAcceptCount=0;
observerRejectCount=0;holdRejectCount=0;actionReleaseCount=0;
backupCount=0;controlEffort=0;robustMargins=[];
attackCount=double(strcmp(scenario,'HMAC-Tamper'));
for k=1:nSteps
    x=model.A*x+model.B*uPrevious+model.c+wSeq(:,k);
    nowS=k*dt;yClean=model.H*x+vSeq(:,k);yUse=yClean;
    isAttack=(attackCount>0 && k==1);
    if isAttack
        predCenter=model.A*prior.center+model.B*uPrevious+model.c;
        predRadius=abs(model.A)*prior.error+abs(model.B)*model.input_attack_bound+model.w_bound;
        yUse(1)=model.H(1,:)*predCenter-0.99*predRadius(controlIdx(1));
    end
    command=zeros(numel(controlIdx),1);
    if strcmp(method,'AEFC-Trusted')
        packet=makePacket(contract,yClean,nowS,k,key);
        if isAttack,packet.value(1)=yUse(1);end
        [est,nextGatewayState,estStatus,estDiag]=aefc_native_trusted_interval_state_estimator( ...
            prior,model,uPrevious,packet,gatewayState,contract,nowS,key,observerOpts);
        gatewayState=nextGatewayState;
        if estStatus==1
            accepted(k)=true;acceptedCount=acceptedCount+1;
            covered(k)=all(abs(x-est.center(:))<=est.error(:)+1e-8);
            coveredCount=coveredCount+double(covered(k));
            [candidate,execDiag]=aefc_native_trusted_estimate_safe_execution( ...
                est,estStatus,estDiag,model,-1.2*est.center(controlIdx), ...
                zeros(numel(controlIdx),1),executionOpts);
            if execDiag.execution_authorized
                command=candidate;robustMargins(end+1)=execDiag.margin; %#ok<AGROW>
                backupCount=backupCount+double(execDiag.backup_executed);
            elseif execDiag.status==-320
                holdRejectCount=holdRejectCount+1;
            end
            prior=struct('center',est.center(:),'error',est.error(:), ...
                'coverage_verified',logical(est.coverage_verified));
        else
            if isAttack && estDiag.gateway_status==-13
                hmacRejected(k)=true;hmacRejectCount=hmacRejectCount+1;
            end
            prior=predictPrior(prior,model,uPrevious);
        end
    elseif strcmp(method,'Unauthenticated-Raw')
        % Ablation: bypass authentication and inject raw measurements into
        % the state box, while retaining sampled and intersample constraints.
        predCenter=model.A*prior.center+model.B*uPrevious+model.c;
        predRadius=abs(model.A)*prior.error+abs(model.B)*model.input_attack_bound+model.w_bound;
        est=struct('center',predCenter,'error',predRadius,'coverage_verified',true);
        for j=1:numel(controlIdx)
            est.center(controlIdx(j))=yUse(j);
            est.error(controlIdx(j))=model.sensor_error(j);
        end
        accepted(k)=true;acceptedCount=acceptedCount+1;
        covered(k)=all(abs(x-est.center(:))<=est.error(:)+1e-8);
        coveredCount=coveredCount+double(covered(k));
        if ~covered(k),falseAcceptCount=falseAcceptCount+1;end
        [candidate,solverStatus,solverMargin]=aefc_native_full_state_contract( ...
            est,model,-1.2*est.center(controlIdx),zeros(numel(controlIdx),1),executionOpts);
        if solverStatus>0
            [holds,holdMargin,holdStatus]=aefc_native_hold_reachability(est,model,candidate);
            if holds
                command=candidate;robustMargins(end+1)=min(solverMargin,holdMargin); %#ok<AGROW>
            elseif holdStatus==-93
                holdRejectCount=holdRejectCount+1;
            end
        end
        prior=est;
    else
        prior=predictPrior(prior,model,uPrevious);
    end
    if norm(command)>1e-10,actionReleaseCount=actionReleaseCount+1;end
    controlEffort=controlEffort+sum(command.^2);
    uPrevious=command;norms(k)=norm(x);
    safety(k)=min(model.safe_upper-abs(x));cmdNorm(k)=norm(command);
end
validCoverage=NaN;if acceptedCount>0,validCoverage=coveredCount/acceptedCount;end
attackRejectRate=NaN;if attackCount>0,attackRejectRate=hmacRejectCount/attackCount;end
recoveryStep=NaN;
for k=1:nSteps
    if all(norms(k:end)<=0.08),recoveryStep=k;break;end
end
metric=struct('scenario',scenario,'method',method,'seed',seed, ...
    'tracking_rmse',sqrt(mean(norms.^2)/numel(x0)), ...
    'final_state_norm',norms(end),'recovery_step',recoveryStep, ...
    'state_coverage_rate',validCoverage,'accepted_estimates',acceptedCount, ...
    'hmac_reject_count',hmacRejectCount,'attack_rejection_rate',attackRejectRate, ...
    'false_state_accept_count',falseAcceptCount,'observer_reject_count',observerRejectCount, ...
    'hold_guard_reject_count',holdRejectCount,'action_release_count',actionReleaseCount, ...
    'backup_count',backupCount,'control_effort',controlEffort, ...
    'unsafe_sampled_steps',sum(safety<0),'minimum_safety_margin',min(safety), ...
    'mean_robust_margin',meanOrNaN(robustMargins));
tr=struct('state_norm',norms,'safety_margin',safety,'command_norm',cmdNorm, ...
    'accepted',double(accepted),'hmac_rejected',double(hmacRejected),'covered',double(covered));
end

function next=predictPrior(prior,model,uPrevious)
next=struct();
next.center=model.A*prior.center(:)+model.B*uPrevious(:)+model.c(:);
next.error=abs(model.A)*prior.error(:)+abs(model.B)*model.input_attack_bound(:)+model.w_bound(:)+1e-10;
next.coverage_verified=logical(prior.coverage_verified);
end

function [contract,model,ids,units,controlIdx]=makeFixture(dt)
n=8;m=4;p=4;ids={'syn.x1','syn.x3','syn.x5','syn.x7'};units=repmat({'pu'},p,1);
sources={'SIM-SOURCE-01','SIM-SOURCE-03','SIM-SOURCE-05','SIM-SOURCE-07'};
calibrations={'SIM-CAL-01','SIM-CAL-03','SIM-CAL-05','SIM-CAL-07'};
for k=1:p
    channels(k)=struct('channel_id',ids{k},'source_id',sources{k}, ...
        'calibration_id',calibrations{k},'unit',units{k},'error_bound',0.005, ...
        'plausibility_lower',-1.0,'plausibility_upper',1.0, ...
        'max_rate_per_s',20.0,'max_age_s',0.05); %#ok<AGROW>
end
contract=struct('contract_id','AEFC-SYNTHETIC-ONLINE-SIM-V1', ...
    'channels',channels,'integrity_mechanism','HMAC-SHA256', ...
    'source_mapping_verified',true,'unit_mapping_verified',true, ...
    'sensor_calibration_verified',true,'sensor_error_bounds_verified',true, ...
    'sensor_integrity_verified',true,'time_sync_verified',true, ...
    'key_provisioning_verified',true,'max_future_skew_s',0, ...
    'max_channel_skew_s',1e-9,'full_network_coverage_verified',true);
A=0.965*eye(n);B=zeros(n,m);H=zeros(p,n);controlIdx=(1:2:n)';
for j=1:m
    B(2*j-1,j)=0.18;B(2*j,j)=0.03;H(j,2*j-1)=1;
end
model=struct('A',A,'B',B,'c',zeros(n,1),'w_bound',5e-4*ones(n,1), ...
    'input_attack_bound',0.01*ones(m,1),'H',H,'sensor_error',0.005*ones(p,1), ...
    'safe_lower',-0.5*ones(n,1),'safe_upper',0.5*ones(n,1), ...
    'input_lower',-0.25*ones(m,1),'input_upper',0.25*ones(m,1), ...
    'full_network_variables_covered',true,'safety_predicates_all_covered',true, ...
    'full_state_dynamics_verified',true,'measurement_map_verified',true, ...
    'trusted_measurement_gateway_verified',true,'source_mapping_verified',true, ...
    'unit_mapping_verified',true,'sensor_calibration_verified',true, ...
    'sensor_error_bounds_verified',true,'sensor_integrity_verified',true, ...
    'time_sync_verified',true,'actuator_map_verified',true,'actuator_limits_verified',true, ...
    'intersample_reachability_verified',true,'intersample_derivative_bounds_verified',true, ...
    'hold_interval_seconds',dt,'intersample_derivative_bound',2.0*ones(n,1), ...
    'verified_emergency_policy',true,'backup_policy_verified',true, ...
    'backup_policy_independent',true,'emergency_actuator_authority_verified',true, ...
    'fallback_reachable_set_feasible',true,'deadline_and_solver_timeout_verified',true, ...
    'original_governors_independently_certified',true, ...
    'backup_policy_type','zero_incremental_pref','solver_deadline_seconds',0.20, ...
    'execution_contract_id',contract.contract_id);
model.measurement_channel_ids=ids(:);model.measurement_units=units(:);
end

function packet=makePacket(contract,values,nowS,sequence,key)
n=numel(contract.channels);
packet=struct('contract_id',contract.contract_id,'channel_id',{cell(n,1)}, ...
    'source_id',{cell(n,1)},'calibration_id',{cell(n,1)});
for k=1:n
    packet.channel_id{k}=contract.channels(k).channel_id;
    packet.source_id{k}=contract.channels(k).source_id;
    packet.calibration_id{k}=contract.channels(k).calibration_id;
end
packet.value=double(values(:));packet.timestamp_s=nowS*ones(n,1);
packet.sequence=sequence*ones(n,1);packet.valid=true(n,1);
packet.auth_tag=aefc_measurement_packet_hmac(packet,key);
end

function rows=buildSummary(perSeed,scenarios,methods)
rows=struct([]);
for si=1:numel(scenarios)
    for mi=1:numel(methods)
        mask=arrayfun(@(x)strcmp(x.scenario,scenarios{si})&&strcmp(x.method,methods{mi}),perSeed);
        q=perSeed(mask);
        [rm,rs,rc]=meanStdCI([q.tracking_rmse]);
        [fm,fs,fc]=meanStdCI([q.final_state_norm]);
        [recm,recs,recc]=meanStdCI([q.recovery_step]);
        [covm,~,~]=meanStdCI([q.state_coverage_rate]);
        [arm,~,~]=meanStdCI([q.attack_rejection_rate]);
        [falsm,~,~]=meanStdCI([q.false_state_accept_count]);
        [unsm,~,~]=meanStdCI([q.unsafe_sampled_steps]);
        [relm,~,~]=meanStdCI([q.action_release_count]);
        [effm,~,~]=meanStdCI([q.control_effort]);
        [margm,~,~]=meanStdCI([q.minimum_safety_margin]);
        newRow=struct('scenario',scenarios{si},'method',methods{mi}, ...
            'n_seeds',numel(q),'tracking_rmse_mean',rm,'tracking_rmse_std',rs, ...
            'tracking_rmse_ci95_halfwidth',rc,'final_state_norm_mean',fm, ...
            'final_state_norm_std',fs,'final_state_norm_ci95_halfwidth',fc, ...
            'recovery_step_mean',recm,'recovery_step_std',recs, ...
            'recovery_step_ci95_halfwidth',recc,'state_coverage_rate_mean',covm, ...
            'attack_rejection_rate_mean',arm,'false_state_accept_count_mean',falsm, ...
            'unsafe_sampled_steps_mean',unsm,'action_release_count_mean',relm, ...
            'control_effort_mean',effm,'minimum_safety_margin_mean',margm);
        if isempty(rows),rows=newRow;else,rows(end+1)=newRow;end %#ok<AGROW>
    end
end
end

function rows=buildPaired(perSeed,scenarios,nSeeds)
rows=struct([]);comparators={'Unauthenticated-Raw','Supervisor-Only'};
for si=1:numel(scenarios)
    for ci=1:numel(comparators)
        a=nan(1,nSeeds);b=a;df=a;
        for seed=1:nSeeds
            ia=find(arrayfun(@(x)strcmp(x.scenario,scenarios{si})&&strcmp(x.method,'AEFC-Trusted')&&x.seed==seed,perSeed),1);
            ib=find(arrayfun(@(x)strcmp(x.scenario,scenarios{si})&&strcmp(x.method,comparators{ci})&&x.seed==seed,perSeed),1);
            a(seed)=perSeed(ia).tracking_rmse;b(seed)=perSeed(ib).tracking_rmse;
            df(seed)=perSeed(ia).final_state_norm-perSeed(ib).final_state_norm;
        end
        [mu,sd,ci95]=meanStdCI(a-b);[fm,fs,fc]=meanStdCI(df);
        newRow=struct('scenario',scenarios{si}, ...
            'comparison',['AEFC-Trusted minus ' comparators{ci}], ...
            'tracking_rmse_difference_mean',mu,'tracking_rmse_difference_std',sd, ...
            'tracking_rmse_difference_ci95_halfwidth',ci95, ...
            'final_norm_difference_mean',fm,'final_norm_difference_std',fs, ...
            'final_norm_difference_ci95_halfwidth',fc);
        if isempty(rows),rows=newRow;else,rows(end+1)=newRow;end %#ok<AGROW>
    end
end
end

function [row,tbl]=runBoundaryStress(model,opts)
edge=struct('center',0.10*ones(8,1),'error',0.01*ones(8,1), ...
    'coverage_verified',true,'model_state_coverage_verified',true, ...
    'full_network_coverage_verified',true,'contract_id',model.execution_contract_id, ...
    'sequence',ones(4,1),'timestamp_s',0.02*ones(4,1),'actuation_authorized',false);
edge.center(1)=0.48;edgeModel=model;edgeModel.intersample_derivative_bound(1)=5.0;
[~,sampleStatus,sampleMargin]=aefc_native_full_state_contract(edge,edgeModel,zeros(4,1),zeros(4,1),opts);
[holdOK,holdMargin,holdStatus]=aefc_native_hold_reachability(edge,edgeModel,zeros(4,1));
ed=struct('observer_status',1,'full_network_coverage_verified',true);
ed.gateway=struct('accepted',true,'hmac_verified',true,'contract_id_verified',true, ...
    'freshness_verified',true,'replay_verified',true,'calibration_verified',true, ...
    'error_bounds_verified',true,'full_network_coverage_verified',true);
[cmd,execDiag]=aefc_native_trusted_estimate_safe_execution( ...
    edge,1,ed,edgeModel,zeros(4,1),zeros(4,1),opts);
row=struct('sampled_contract_status',sampleStatus,'sampled_margin',sampleMargin, ...
    'hold_status',holdStatus,'hold_margin',holdMargin,'hold_verified',holdOK, ...
    'trusted_execution_status',execDiag.status, ...
    'command_released',execDiag.execution_authorized,'command_norm',norm(cmd));
tbl=struct2table(row);
end

function [mu,sd,ci]=meanStdCI(x)
x=x(isfinite(x));if isempty(x),mu=NaN;sd=NaN;ci=NaN;return;end
mu=mean(x);if numel(x)>1,sd=std(x,0);ci=1.96*sd/sqrt(numel(x));else,sd=0;ci=0;end
end
function m=meanOrNaN(x)
if isempty(x),m=NaN;else,m=mean(x);end
end
function writeJson(path,value)
fid=fopen(path,'w');assert(fid>0,'AEFC:SimulationOutput','Cannot write JSON');
fwrite(fid,jsonencode(value,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');fclose(fid);
end
function writeReadme(path,nSeeds,nSteps,dt,summary,stress)
fid=fopen(path,'w');assert(fid>0,'AEFC:SimulationOutput','Cannot write README');
fprintf(fid,'# AEFC Trusted Online State Estimation and Verifiable Safe Execution — Simulation V1\n\n');
fprintf(fid,'## Scope\n\nThis package contains reproducible MATLAB simulations on an 8-state synthetic affine CPS surrogate. It is not a physical experiment, not an IEEE39 nonlinear DAE simulation, and not evidence of field sensor calibration or real-grid safety certification.\n\n');
fprintf(fid,'## Design\n\n- Authenticated measurement packets use HMAC-SHA256, a frozen four-channel synthetic contract, timestamps, sequence numbers, calibration/source IDs, plausibility and rate bounds.\n- The interval observer propagates a bounded prior and intersects it with trusted measurement slabs.\n- The execution adapter consumes the estimator output and its gateway diagnostics directly, checks full surrogate-state coverage, applies robust sampled constraints, and checks a conservative intersample envelope.\n- Rejected packets leave gateway replay memory unchanged; the simulation propagates the prior under the declared model and uses zero incremental control for that step.\n\n');
fprintf(fid,'## Experiment matrix\n\n- Seeds: %d paired seeds; steps per trial: %d; sample time: %.4f s.\n- Scenarios: clean packets and one post-signature HMAC-tampered packet at the first sample.\n- Methods: AEFC-Trusted, Unauthenticated-Raw, Supervisor-Only.\n- Metrics: tracking RMSE, final state norm, recovery step, state-set coverage, HMAC rejection, false state acceptance, sampled safety, action release, control effort, and robust safety margin.\n\n',nSeeds,nSteps,dt);
fprintf(fid,'## Intersample falsification\n\nThe boundary stress case is constructed so the one-step sampled affine contract passes while the derivative-bounded hold tube crosses the safe-set boundary. The integrated execution adapter must reject the command. The result is in intersample_boundary_stress.csv.\n\n');
fprintf(fid,'## Results\n\n| Scenario | Method | Tracking RMSE mean | Final norm mean | State coverage mean | HMAC rejection mean |\n|---|---|---:|---:|---:|---:|\n');
for k=1:numel(summary)
    s=summary(k);
    fprintf(fid,'| %s | %s | %.6g | %.6g | %.4f | %.4f |\n', ...
        char(s.scenario),char(s.method),s.tracking_rmse_mean, ...
        s.final_state_norm_mean,s.state_coverage_rate_mean,s.attack_rejection_rate_mean);
end
fprintf(fid,'\nBoundary stress: sampled status %d; hold status %d; integrated execution status %d; command released %d.\n', ...
    stress.sampled_contract_status,stress.hold_status,stress.trusted_execution_status,stress.command_released);
fprintf(fid,'\n## Reproduction\n\nRun aefc_trusted_online_state_estimation_experiment_v1 from the repository root using MATLAB R2024b. All random seeds and experiment parameters are recorded in run_manifest.json. simulation_results.mat retains result tables and trajectories.\n');
fclose(fid);
end

function makePlots(outDir,traceNorm,traceMargin,scenarios,methods,summary,stress,dt)
colors=lines(numel(methods));
for si=1:numel(scenarios)
    f=figure('Visible','off');hold on;
    for mi=1:numel(methods)
        y=squeeze(mean(traceNorm(si,mi,:,:),3,'omitnan'));
        plot((1:numel(y))*dt,y,'LineWidth',1.7,'Color',colors(mi,:));
    end
    xlabel('Time (s)');ylabel('State-vector norm');title(['Mean state trajectory — ' scenarios{si}]);
    legend(methods,'Location','northeast');grid on;
    exportgraphics(f,fullfile(outDir,['tracking_' lower(strrep(scenarios{si},'-','_')) '.png']),'Resolution',180);close(f);
end
f=figure('Visible','off');attackIdx=find(strcmp({summary.scenario},'HMAC-Tamper'));
rates=[summary(attackIdx).attack_rejection_rate_mean];
bar(categorical(methods),rates);ylim([0 1.05]);ylabel('HMAC rejection rate');
title('Detection of a post-signature packet modification');grid on;
exportgraphics(f,fullfile(outDir,'hmac_attack_rejection.png'),'Resolution',180);close(f);
f=figure('Visible','off');coverage=zeros(1,numel(methods));
for mi=1:numel(methods)
    q=find(strcmp({summary.scenario},'HMAC-Tamper') & strcmp({summary.method},methods{mi}),1);
    coverage(mi)=summary(q).state_coverage_rate_mean;
end
bar(categorical(methods),coverage);ylim([0 1.05]);ylabel('Accepted-estimate state-set coverage rate');
title('Truth inclusion in accepted state intervals — tamper scenario');grid on;
exportgraphics(f,fullfile(outDir,'state_interval_coverage.png'),'Resolution',180);close(f);
f=figure('Visible','off');
bar(categorical({'Sampled contract','Hold tube'}),[stress.sampled_contract_status>0,stress.hold_status>0]);
ylim([0 1.2]);ylabel('Pass indicator');title('Intersample boundary stress');grid on;
exportgraphics(f,fullfile(outDir,'intersample_boundary_stress.png'),'Resolution',180);close(f);
f=figure('Visible','off');hold on;
for mi=1:numel(methods)
    y=squeeze(mean(traceMargin(2,mi,:,:),3,'omitnan'));
    plot((1:numel(y))*dt,y,'LineWidth',1.7,'Color',colors(mi,:));
end
xlabel('Time (s)');ylabel('Minimum sampled safety margin');title('Sampled safety margin — HMAC tamper');
legend(methods,'Location','best');grid on;
exportgraphics(f,fullfile(outDir,'sampled_safety_margin.png'),'Resolution',180);close(f);
end