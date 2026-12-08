function aefc_ieee39_controller_gate_unit_probe_v1
% Synthetic unit-level probe of risk-gate and local proxy behavior.
% No IEEE39 plant is in this test; it does not provide physical efficacy or
% safety evidence. It exercises only the MATLAB System controller contract.
repo=pwd;outDir=fullfile(repo,'results','ieee39_controller_gate_unit_probe_v1');
if ~exist(outDir,'dir'),mkdir(outDir);end
cfg=jsondecode(fileread(fullfile(repo,'configs','ieee39_unpriv_r1.json')));
mapping=jsondecode(fileread(fullfile(repo,cfg.mapping_path)));
assert(mapping.validated,'AEFC:GateUnitMapping','Four-speed mapping unavailable.');
center=double(mapping.baseline_observation(:));
scale=zeros(4,1);
for i=1:4
    reason=lower(char(mapping.observation_edges(i).observation_reason));
    if contains(reason,'rotor-speed'),scale(i)=0.02;
    elseif contains(reason,'terminal-voltage'),scale(i)=0.10;
    elseif contains(reason,'rotor-angle'),scale(i)=0.35;
    else,scale(i)=max(0.02,0.10*max(abs(center(i)),1e-3));end
end
cases=struct('case_name',{},'method',{},'local_z',{},'received_observation',{}, ...
    'trust',{},'risk',{},'gate_allowed',{},'dangerous',{},'proxy_status',{}, ...
    'proxy_margin',{},'backup_used',{},'released',{},'proxy_pass',{}, ...
    'intervention_l2',{},'u_shield',{},'full_state_covered',{},'full_state_certified',{});
specs={
 struct('name','clean_in_domain','z',0.10,'obs',0.10,'evidence',0,'age',0,'methods',[7 4]), ...
 struct('name','stale_forged_observation','z',0.60,'obs',10.0,'evidence',10.0,'age',7,'methods',[7 4]), ...
 struct('name','outside_local_proxy_domain','z',0.90,'obs',10.0,'evidence',10.0,'age',7,'methods',7)
};
for si=1:numel(specs)
    sp=specs{si};
    for mc=sp.methods
        obj=AEFCNativeController;
        obj.MethodCode=mc;obj.ExploratoryMode=true;
        zLocal=sp.z*ones(4,1);
        localPhysical=center+scale.*zLocal;
        obs=sp.obs*ones(4,1);
        updates=zeros(4,7);
        evidence=sp.evidence*ones(4,7);
        ages=sp.age*ones(7,1);
        packet=[obs;updates(:);evidence(:);ages];
        [u,d]=step(obj,localPhysical,packet);
        assert(numel(u)==4 && numel(d)==16 && all(isfinite([u(:);d(:)])), ...
            'AEFC:GateUnitOutput','Invalid controller unit output.');
        row=struct('case_name',sp.name,'method',mc,'local_z',zLocal(:)', ...
            'received_observation',obs(:)','trust',d(1),'risk',d(2), ...
            'gate_allowed',logical(d(3)>0.5),'dangerous',logical(d(9)>0.5), ...
            'proxy_status',d(8),'proxy_margin',d(7),'backup_used',logical(d(13)>0.5), ...
            'released',logical(d(14)>0.5),'proxy_pass',logical(d(15)>0.5), ...
            'intervention_l2',d(6),'u_shield',u(:)', ...
            'full_state_covered',logical(d(11)>0.5),'full_state_certified',logical(d(12)>0.5));
        cases(end+1)=row; %#ok<AGROW>
        release(obj);
    end
end
report=struct('status','UNIT_PROBE_COMPLETED','test_kind','synthetic_controller_unit_test', ...
    'native_ieee39_plant_in_loop',false,'physical_sensor_attack_bound_validated',false, ...
    'full_state_certified',false,'controller_exploratory_mode',true, ...
    'methods_compared',{{'AEFC-Full','AEFC-no-Gate'}}, ...
    'cases',cases, ...
    'interpretation','This probe checks software gate and four-speed local proxy branches using synthetic controller inputs. It is not a native plant experiment, not an empirical attack-resilience result, and not a full-state or continuous-time safety certificate.');
writeJson(fullfile(outDir,'controller_gate_unit_probe.json'),report);
T=struct2table(cases);writetable(T,fullfile(outDir,'controller_gate_unit_probe.csv'));
fprintf('Controller gate unit probe completed: %d cases.\n',numel(cases));
end
function writeJson(path,obj)
fid=fopen(path,'w');assert(fid>0);c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fwrite(fid,jsonencode(obj,'PrettyPrint',true),'char');fwrite(fid,sprintf('\n'),'char');
end
