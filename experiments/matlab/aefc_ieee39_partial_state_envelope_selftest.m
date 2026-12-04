function aefc_ieee39_partial_state_envelope_selftest
% Synthetic mapping test only; does not establish IEEE39 sensor calibration.
contract.contract_id='SYNTHETIC-PARTIAL-STATE-ONLY';
contract.channels=repmat(struct('channel_id','','unit','pu'),36,1);
ids=cell(36,1);v=zeros(36,1);lo=zeros(36,1);hi=zeros(36,1);
genNames={'gen1','gen2','gen3','gen4','gen5','gen6','gen7','gen8','gen9','gen10'};
for g=1:10
 k=(g-1)*3;
 contract.channels(k+1).channel_id=[genNames{g} '.rotor_speed'];
 contract.channels(k+2).channel_id=[genNames{g} '.terminal_voltage'];
 contract.channels(k+3).channel_id=[genNames{g} '.rotor_electrical_angle'];
 contract.channels(k+1).unit='pu';contract.channels(k+2).unit='pu';
 contract.channels(k+3).unit='rad';
 v(k+1)=1+0.001*g;v(k+2)=1+0.002*g;v(k+3)=0.1*g;
end
for k=1:3
 contract.channels(30+k).channel_id=sprintf('bus16_1.voltage.phase_%s',lower(char('A'+k-1)));
 contract.channels(30+k).unit='V';v(30+k)=230e3+k;
 contract.channels(33+k).channel_id=sprintf('line_b16_b17.current.phase_%s',lower(char('A'+k-1)));
 contract.channels(33+k).unit='A';v(33+k)=100+k;
end
for k=1:36
 ids{k}=contract.channels(k).channel_id;
 lo(k)=v(k)-0.01;hi(k)=v(k)+0.01;
end
snapshot=struct('valid',true,'contract_id',contract.contract_id, ...
 'channel_id',{ids},'center',v,'lower',lo,'upper',hi, ...
 'full_network_coverage_verified',false,'actuation_authorized',false);
p=aefc_ieee39_partial_state_envelope(snapshot,contract);
assert(p.valid && p.channel_count==36 && p.generator_count==10);
assert(~p.full_network_coverage_verified && ~p.actuation_authorized);
assert(abs(p.generator(2).relative_rotor_angle.center-0.1)<1e-12);
assert(abs(p.generator(2).relative_rotor_angle.lower-0.08)<1e-12);
assert(abs(p.generator(2).relative_rotor_angle.upper-0.12)<1e-12);
assert(p.bus16_voltage(1).phase=='A' && p.b16_b17_current(3).phase=='C');
bad=snapshot;bad.channel_id{1}='wrong.channel';
pBad=aefc_ieee39_partial_state_envelope(bad,contract);
assert(~pBad.valid && ~pBad.actuation_authorized);
fprintf('PARTIAL IEEE39 OBSERVED-STATE ENVELOPE SELFTEST PASS: 30 generator + 6 pilot channels; full-state and actuation flags remain false.\\n');
end
