function [snapshot,nextState,diag] = aefc_trusted_measurement_gateway(packet,state,contract,now_s,authKey)
% Atomic trusted-measurement ingress. A packet is accepted only if its
% complete channel map, HMAC, calibration IDs, freshness, sequence order,
% plausibility range, slew bounds, and declared measurement-error intervals
% all pass. Rejection leaves the last accepted memory unchanged.
%
% IMPORTANT: acceptance is conditional on externally verified contract
% flags. The current IEEE39 contract intentionally keeps those flags false
% until sensor calibration, time sync, key provisioning, and error bounds
% have independent evidence. This routine alone is not a full-state observer.
snapshot=struct('valid',false,'channel_id',{{}},'source_id',{{}}, ...
    'calibration_id',{{}},'unit',{{}},'center',[],'error_bound',[], ...
    'lower',[],'upper',[],'timestamp_s',[],'sequence',[], ...
    'contract_id','','full_network_coverage_verified',false, ...
    'actuation_authorized',false);
nextState=state;
diag=struct('status',-10,'accepted',false,'accepted_channel_count',0, ...
    'rejected_channel_index',0,'rejected_channel_id','','reason','', ...
    'hmac_verified',false,'contract_id_verified',false,'freshness_verified',false,'replay_verified',false, ...
    'calibration_verified',false,'error_bounds_verified',false, ...
    'full_network_coverage_verified',false,'actuation_authorized',false);

if ~isstruct(contract) || ~isfield(contract,'channels') || isempty(contract.channels) || ...
        ~isfield(contract,'contract_id') || isempty(contract.contract_id) || ...
        ~isfield(contract,'full_network_coverage_verified') || ...
        ~isscalar(contract.full_network_coverage_verified)
    diag.reason='missing measurement contract or contract identity';return;
end
flags={'source_mapping_verified','unit_mapping_verified', ...
    'sensor_calibration_verified','sensor_error_bounds_verified', ...
    'sensor_integrity_verified','time_sync_verified','key_provisioning_verified'};
for k=1:numel(flags)
    if ~isfield(contract,flags{k}) || ~logical(contract.(flags{k}))
        diag.status=-10;diag.reason=['contract prerequisite not verified: ' flags{k}];return;
    end
end
if ~isfield(contract,'integrity_mechanism') || ...
        ~strcmpi(char(contract.integrity_mechanism),'HMAC-SHA256')
    diag.status=-10;diag.reason='unsupported or unverified integrity mechanism';return;
end
rawChannels=contract.channels;
if iscell(rawChannels),channels=rawChannels(:);else,channels=num2cell(rawChannels(:));end
n=numel(channels);
neededPacket={'contract_id','channel_id','source_id','value','timestamp_s','sequence','valid','calibration_id','auth_tag'};
for k=1:numel(neededPacket)
    if ~isfield(packet,neededPacket{k})
        diag.status=-11;diag.reason=['missing packet field: ' neededPacket{k}];return;
    end
end
if ~isnumeric(now_s) || ~isscalar(now_s) || ~isfinite(now_s)
    diag.status=-11;diag.reason='invalid receiver time';return;
end
try
    ids=toCellText(packet.channel_id);src=toCellText(packet.source_id);
    cal=toCellText(packet.calibration_id);
catch
    diag.status=-11;diag.reason='invalid packet text fields';return;
end
v=double(packet.value(:));ts=double(packet.timestamp_s(:));seq=double(packet.sequence(:));
validRaw=double(packet.valid(:));
if numel(ids)~=n || numel(unique(ids))~=n || numel(src)~=n || ...
        numel(cal)~=n || numel(v)~=n || numel(ts)~=n || ...
        numel(seq)~=n || numel(validRaw)~=n
    diag.status=-11;diag.reason='packet channel count, uniqueness, or vector dimensions mismatch';return;
end
contractIds=cell(n,1);order=zeros(n,1);
for i=1:n
    contractIds{i}=char(channels{i}.channel_id);
    idx=find(strcmp(ids,contractIds{i}));
    if numel(idx)~=1
        diag.status=-12;diag.reason='missing, duplicated, or unexpected channel ID';
        diag.rejected_channel_id=contractIds{i};return;
    end
    order(i)=idx;
end
if numel(unique(ids))~=n || any(~ismember(ids,contractIds))
    diag.status=-12;diag.reason='unexpected channel ID';return;
end
% Reorder the packet into the frozen contract order before all checks.
v=v(order);ts=ts(order);seq=seq(order);validRaw=validRaw(order);
src=src(order);cal=cal(order);
if any(~isfinite(v)) || any(~isfinite(ts)) || any(~isfinite(seq)) || ...
        any(seq<0) || any(seq~=floor(seq)) || ...
        any(~isfinite(validRaw)) || any(validRaw~=0 & validRaw~=1)
    diag.status=-11;diag.reason='nonfinite values/timestamps, invalid sequence, or non-binary validity flag';return;
end
valid=logical(validRaw);
if isempty(authKey)
    diag.status=-13;diag.reason='no externally provisioned HMAC key';return;
end
if ~aefc_verify_measurement_packet_hmac(packet,authKey)
    diag.status=-13;diag.reason='HMAC-SHA256 verification failed';return;
end
diag.hmac_verified=true;
if ~strcmp(char(packet.contract_id),char(contract.contract_id))
    diag.status=-12;diag.reason='packet contract identity mismatch';return;
end
diag.contract_id_verified=true;

epsBound=zeros(n,1);lo=zeros(n,1);hi=zeros(n,1);
maxAge=zeros(n,1);maxRate=zeros(n,1);plausLo=zeros(n,1);plausHi=zeros(n,1);
expectedSource=cell(n,1);expectedCalibration=cell(n,1);units=cell(n,1);
for i=1:n
    c=channels{i};
    fields={'error_bound','plausibility_lower','plausibility_upper','max_rate_per_s','max_age_s'};
    for j=1:numel(fields)
        if ~isfield(c,fields{j}) || ~isnumeric(c.(fields{j})) || ...
                ~isscalar(c.(fields{j})) || ~isfinite(c.(fields{j}))
            diag.status=-20;diag.reason=['missing or unbounded channel contract field: ' fields{j}];
            diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
        end
    end
    epsBound(i)=double(c.error_bound);
    plausLo(i)=double(c.plausibility_lower);plausHi(i)=double(c.plausibility_upper);
    maxRate(i)=double(c.max_rate_per_s);maxAge(i)=double(c.max_age_s);
    if epsBound(i)<0 || plausLo(i)>plausHi(i) || maxRate(i)<0 || maxAge(i)<=0
        diag.status=-20;diag.reason='invalid error, range, rate, or age bound';
        diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
    end
    if ~isfield(c,'source_id') || ~isfield(c,'calibration_id') || ...
            ~isfield(c,'unit') || isempty(c.source_id) || isempty(c.calibration_id) || isempty(c.unit)
        diag.status=-20;diag.reason='missing source, calibration, or unit identity';
        diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
    end
    expectedSource{i}=char(c.source_id);expectedCalibration{i}=char(c.calibration_id);
    units{i}=char(c.unit);
    if ~strcmp(src{i},expectedSource{i}) || ~strcmp(cal{i},expectedCalibration{i})
        diag.status=-17;diag.reason='source identity or calibration ID mismatch';
        diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
    end
end
if any(~valid)
    i=find(~valid,1);diag.status=-14;diag.reason='source marked sample invalid or dropped';
    diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
end
if any(v<plausLo | v>plausHi)
    i=find(v<plausLo | v>plausHi,1);diag.status=-18;diag.reason='measurement outside declared plausibility range';
    diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
end
if ~isfield(contract,'max_future_skew_s') || ~isfield(contract,'max_channel_skew_s') || ...
        ~isnumeric(contract.max_future_skew_s) || ~isscalar(contract.max_future_skew_s) || ...
        ~isfinite(contract.max_future_skew_s) || ...
        ~isnumeric(contract.max_channel_skew_s) || ~isscalar(contract.max_channel_skew_s) || ...
        ~isfinite(contract.max_channel_skew_s) || ...
        contract.max_future_skew_s<0 || contract.max_channel_skew_s<0
    diag.status=-10;diag.reason='missing time-synchronization bounds';return;
end
if max(ts)-min(ts)>double(contract.max_channel_skew_s) || ...
        any(ts>double(now_s)+double(contract.max_future_skew_s)) || ...
        any(double(now_s)-ts>maxAge)
    i=find(ts>double(now_s)+double(contract.max_future_skew_s) | ...
        double(now_s)-ts>maxAge,1);
    if isempty(i),i=1;end
    diag.status=-15;diag.reason='stale, future-dated, or cross-channel time-skew violation';
    diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
end
diag.freshness_verified=true;

if isempty(state)
    state=struct('contract_id',char(contract.contract_id),'channel_id',{contractIds},'last_timestamp_s',-inf(n,1), ...
        'last_sequence',-inf(n,1),'last_value',nan(n,1),'initialized',false(n,1));
end
if ~isstruct(state) || ~isfield(state,'contract_id') || ...
        ~strcmp(char(state.contract_id),char(contract.contract_id)) || ...
        ~isfield(state,'channel_id') || ...
        ~isequal(toCellText(state.channel_id),contractIds) || ...
        ~isfield(state,'last_timestamp_s') || ~isfield(state,'last_sequence') || ...
        ~isfield(state,'last_value') || ~isfield(state,'initialized') || ...
        numel(state.last_timestamp_s)~=n || numel(state.last_sequence)~=n || ...
        numel(state.last_value)~=n || numel(state.initialized)~=n
    diag.status=-11;diag.reason='receiver memory does not match frozen channel contract';return;
end
for i=1:n
    if state.initialized(i)
        dt=ts(i)-state.last_timestamp_s(i);
        if dt<=0 || seq(i)<=state.last_sequence(i)
            diag.status=-16;diag.reason='replayed or out-of-order sample';
            diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
        end
        if abs(v(i)-state.last_value(i))>maxRate(i)*dt+2*epsBound(i)+1e-12
            diag.status=-19;diag.reason='measurement slew exceeds declared physical rate bound';
            diag.rejected_channel_index=i;diag.rejected_channel_id=contractIds{i};return;
        end
    end
end
diag.replay_verified=true;
lower=v-epsBound;upper=v+epsBound;
% Atomic acceptance: update no channel memory unless every channel passes.
nextState=struct('contract_id',char(contract.contract_id),'channel_id',{contractIds},'last_timestamp_s',ts, ...
    'last_sequence',seq,'last_value',v,'initialized',true(n,1));
snapshot=struct('valid',true,'channel_id',{contractIds},'source_id',{src}, ...
    'calibration_id',{cal},'unit',{units},'center',v, ...
    'error_bound',epsBound,'lower',lower,'upper',upper, ...
    'timestamp_s',ts,'sequence',seq,'contract_id',char(contract.contract_id), ...
    'full_network_coverage_verified',logical(contract.full_network_coverage_verified), ...
    'actuation_authorized',false);
diag.status=1;diag.accepted=true;diag.accepted_channel_count=n;
diag.calibration_verified=true;diag.error_bounds_verified=true;
diag.reason='all packet and measurement-contract checks passed';
diag.full_network_coverage_verified=logical(contract.full_network_coverage_verified);
diag.actuation_authorized=false;
end

function out=toCellText(x)
if ischar(x),out={x};elseif isstring(x),out=cellstr(x(:));elseif iscell(x)
    out=cell(size(x));for k=1:numel(x),out{k}=char(x{k});end;out=out(:);
else,error('AEFC:GatewayText','Unsupported text field type');end
end
