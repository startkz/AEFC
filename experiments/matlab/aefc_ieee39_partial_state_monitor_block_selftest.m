function aefc_ieee39_partial_state_monitor_block_selftest
contract=jsondecode(fileread('configs/ieee39_trusted_measurement_contract_v1.json'));
rawChannels=contract.channels;
if iscell(rawChannels),channels=rawChannels(:);else,channels=num2cell(rawChannels(:));end
n=36;ids=cell(n,1);v=zeros(n,1);lo=zeros(n,1);hi=zeros(n,1);
for k=1:n
 ids{k}=char(channels{k}.channel_id);
 v(k)=k/10;lo(k)=v(k)-0.01;hi(k)=v(k)+0.01;
end
gwStatus=[1;1;1;1;1;1;1;n];
mon=AEFCIEEE39PartialStateMonitor;
[c,l,u,s]=step(mon,v,lo,hi,gwStatus);
assert(numel(c)==46 && numel(l)==46 && numel(u)==46);
assert(s(1)==1 && s(2)==36 && s(3)==10);
assert(all(s(4:6)==0)); % never claim full state, dynamic propagation, or actuation
assert(abs(c(32)-(v(6)-v(3)))<1e-12);
badStatus=[-10;0;0;0;0;0;0;0];
[c2,l2,u2,s2]=step(mon,v,lo,hi,badStatus);
assert(s2(1)==0 && all(isinf(l2)&l2<0) && all(isinf(u2)&u2>0));
release(mon);
fprintf('PARTIAL STATE MONITOR BLOCK SELFTEST PASS: 46 bounded observed components; full-state and actuation flags remain false.\\n');
end
