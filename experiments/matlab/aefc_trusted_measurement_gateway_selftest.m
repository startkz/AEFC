function aefc_trusted_measurement_gateway_selftest
% Synthetic protocol tests only. These tests do not calibrate IEEE39 sensors
% and do not authorize physical control.
key='AEFC_TEST_ONLY_NOT_FOR_DEPLOYMENT_2026';
contract=syntheticContract();
truth=[1.0004;1.019;100.4];
p=makePacket(contract,[1.0000;1.0200;100.0],[1;1;1],[1;1;1],true(3,1),key);
[state0]=deal([]);
[snap,state1,d]=aefc_trusted_measurement_gateway(p,state0,contract,1.0,key);
assert(d.status==1 && snap.valid && d.accepted_channel_count==3);
assert(all(truth>=snap.lower-1e-12 & truth<=snap.upper+1e-12), ...
    'AEFC:GatewayTest','Synthetic true values must lie inside reported intervals');
assert(~snap.full_network_coverage_verified && ~snap.actuation_authorized);
assert(isequal(snap.unit,{'pu';'pu';'V'}) && strcmp(state1.contract_id,contract.contract_id));

% Valid next sample updates the state atomically.
p2=makePacket(contract,[1.0005;1.0210;100.5],[1.02;1.02;1.02],[2;2;2],true(3,1),key);
[snap2,state2,d2]=aefc_trusted_measurement_gateway(p2,state1,contract,1.02,key);
assert(d2.status==1 && snap2.valid && all(state2.initialized));

% Tampering after signing must fail HMAC verification.
bad=p2;bad.value(2)=bad.value(2)+0.01;
[s,st,dd]=aefc_trusted_measurement_gateway(bad,state1,contract,1.02,key);
assert(dd.status==-13 && ~s.valid && isequaln(st,state1));

% A packet signed under another contract cannot be replayed against this contract.
pOther=p2;pOther.contract_id='SYNTHETIC-OTHER';
pOther.auth_tag=aefc_measurement_packet_hmac(pOther,key);
[~,st,dd]=aefc_trusted_measurement_gateway(pOther,state1,contract,1.02,key);
assert(dd.status==-12 && isequaln(st,state1));

% Replay and stale/future samples are rejected without state mutation.
[s,st,dd]=aefc_trusted_measurement_gateway(p2,state2,contract,1.02,key);
assert(dd.status==-16 && isequaln(st,state2));
pStale=makePacket(contract,[1.0006;1.022;100.6],[0.5;0.5;0.5],[3;3;3],true(3,1),key);
[s,st,dd]=aefc_trusted_measurement_gateway(pStale,state2,contract,1.02,key);
assert(dd.status==-15 && isequaln(st,state2));
pFuture=makePacket(contract,[1.0006;1.022;100.6],[1.1;1.1;1.1],[3;3;3],true(3,1),key);
[s,st,dd]=aefc_trusted_measurement_gateway(pFuture,state2,contract,1.02,key);
assert(dd.status==-15 && isequaln(st,state2));

% Source validity, source identity, calibration, plausibility and rate checks.
pBad=makePacket(contract,[1.0006;1.022;100.6],[1.04;1.04;1.04],[3;3;3],[true;false;true],key);
[~,st,dd]=aefc_trusted_measurement_gateway(pBad,state2,contract,1.04,key);
assert(dd.status==-14 && isequaln(st,state2));
pBad=p2;pBad.valid=double(pBad.valid);pBad.valid(1)=NaN;
[~,st,dd]=aefc_trusted_measurement_gateway(pBad,state2,contract,1.02,key);
assert(dd.status==-11 && isequaln(st,state2));
pBad=makePacket(contract,[1.0006;1.022;100.6],[1.04;1.04;1.04],[3;3;3],true(3,1),key);
pBad.source_id{1}='UNEXPECTED-SOURCE';pBad.auth_tag=aefc_measurement_packet_hmac(pBad,key);
[~,st,dd]=aefc_trusted_measurement_gateway(pBad,state2,contract,1.04,key);
assert(dd.status==-17 && isequaln(st,state2));
pBad=makePacket(contract,[1.0006;1.022;100.6],[1.04;1.04;1.04],[3;3;3],true(3,1),key);
pBad.calibration_id{1}='CAL-OLD';pBad.auth_tag=aefc_measurement_packet_hmac(pBad,key);
[~,st,dd]=aefc_trusted_measurement_gateway(pBad,state2,contract,1.04,key);
assert(dd.status==-17 && isequaln(st,state2));
pBad=makePacket(contract,[1.0006;1.022;9999],[1.04;1.04;1.04],[3;3;3],true(3,1),key);
pBad.auth_tag=aefc_measurement_packet_hmac(pBad,key);
[~,st,dd]=aefc_trusted_measurement_gateway(pBad,state2,contract,1.04,key);
assert(dd.status==-18 && isequaln(st,state2));

% Keep this rate-violation value inside the plausibility range, so this case
% reaches the slew gate rather than being rejected earlier by the range gate.
pBad=makePacket(contract,[1.15;1.022;100.6],[1.04;1.04;1.04],[3;3;3],true(3,1),key);
[~,st,dd]=aefc_trusted_measurement_gateway(pBad,state2,contract,1.04,key);
assert(dd.status==-19 && isequaln(st,state2));

% Contract gaps and channel-map errors must fail closed.
cBad=contract;cBad.sensor_error_bounds_verified=false;
[~,st,dd]=aefc_trusted_measurement_gateway(p2,state2,cBad,1.02,key);
assert(dd.status==-10 && isequaln(st,state2));
cBad=contract;cBad.max_future_skew_s=[];
[~,st,dd]=aefc_trusted_measurement_gateway(p2,state2,cBad,1.02,key);
assert(dd.status==-10 && isequaln(st,state2));
pMissing=p2;pMissing.channel_id=pMissing.channel_id(1:2);
pMissing.source_id=pMissing.source_id(1:2);pMissing.value=pMissing.value(1:2);
pMissing.timestamp_s=pMissing.timestamp_s(1:2);pMissing.sequence=pMissing.sequence(1:2);
pMissing.valid=pMissing.valid(1:2);pMissing.calibration_id=pMissing.calibration_id(1:2);
pMissing.auth_tag=aefc_measurement_packet_hmac(pMissing,key);
[~,st,dd]=aefc_trusted_measurement_gateway(pMissing,state2,contract,1.02,key);
assert(dd.status==-11 && isequaln(st,state2));
cBad=contract;cBad.channels(2).error_bound=[];
[~,st,dd]=aefc_trusted_measurement_gateway(p2,state2,cBad,1.02,key);
assert(dd.status==-20 && isequaln(st,state2));

% HMAC implementation is deterministic and tag comparison accepts only exact tag.
assert(aefc_verify_measurement_packet_hmac(p2,key));
pTag=p2;
pTag.value(1)=pTag.value(1)+0.01; % mutate signed content without recomputing its tag
assert(~aefc_verify_measurement_packet_hmac(pTag,key));
fprintf('TRUSTED MEASUREMENT GATEWAY SELFTEST PASS: nominal, HMAC tamper, replay, freshness, validity, source/calibration, range, rate, channel-map, and unverified-contract rejection.\n');
end

function c=syntheticContract
ids={'g1.omega','g1.voltage','bus16.phaseA'};
src={'SIM-SOURCE-GEN1','SIM-SOURCE-GEN1','SIM-SOURCE-BUS16'};
cal={'CAL-GEN1-01','CAL-GEN1-01','CAL-BUS16-01'};
units={'pu','pu','V'};
e=[0.001;0.002;0.5];lo=[0.8;0.7;0];hi=[1.2;1.3;1000];
rate=[0.1;2;100];age=[0.05;0.05;0.05];
for k=1:3
 ch(k)=struct('channel_id',ids{k},'source_id',src{k},'calibration_id',cal{k}, ...
  'unit',units{k},'error_bound',e(k),'plausibility_lower',lo(k), ...
  'plausibility_upper',hi(k),'max_rate_per_s',rate(k),'max_age_s',age(k)); %#ok<AGROW>
end
c=struct('contract_id','SYNTHETIC-SELFTEST-ONLY','channels',ch, ...
 'integrity_mechanism','HMAC-SHA256','source_mapping_verified',true, ...
 'unit_mapping_verified',true,'sensor_calibration_verified',true, ...
 'sensor_error_bounds_verified',true,'sensor_integrity_verified',true, ...
 'time_sync_verified',true,'key_provisioning_verified',true, ...
 'max_future_skew_s',0,'max_channel_skew_s',1e-6, ...
 'full_network_coverage_verified',false);
end
function p=makePacket(c,v,t,q,valid,key)
n=numel(c.channels);
p=struct();p.contract_id=c.contract_id;
p.channel_id=cell(n,1);p.source_id=cell(n,1);p.calibration_id=cell(n,1);
for k=1:n
 p.channel_id{k}=c.channels(k).channel_id;
 p.source_id{k}=c.channels(k).source_id;
 p.calibration_id{k}=c.channels(k).calibration_id;
end
p.value=v(:);p.timestamp_s=t(:);p.sequence=q(:);p.valid=logical(valid(:));
p.auth_tag=aefc_measurement_packet_hmac(p,key);
end