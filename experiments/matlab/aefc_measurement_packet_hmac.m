function tagHex = aefc_measurement_packet_hmac(packet,key)
% HMAC-SHA256 over a canonical, channel-ID-sorted measurement packet.
% The key is supplied by the caller; it must never be committed to source.
required={'contract_id','channel_id','source_id','value','timestamp_s','sequence','valid','calibration_id'};
for k=1:numel(required)
    assert(isfield(packet,required{k}),'AEFC:HMACPacket','Missing packet field %s',required{k});
end
contractId=char(packet.contract_id);
assert(~isempty(contractId) && ~contains(contractId,'|') && ~contains(contractId,sprintf('\\n')), ...
    'AEFC:HMACContract','Invalid or delimiter-containing contract ID');
ids=toCellText(packet.channel_id);src=toCellText(packet.source_id);cal=toCellText(packet.calibration_id);
v=double(packet.value(:));t=double(packet.timestamp_s(:));q=double(packet.sequence(:));
validRaw=double(packet.valid(:));n=numel(ids);
assert(numel(validRaw)==n && all(isfinite(validRaw)) && ...
    all(validRaw==0 | validRaw==1),'AEFC:HMACValidity','Validity flags must be finite binary values');
ok=logical(validRaw);
assert(n>0 && numel(src)==n && numel(cal)==n && numel(v)==n && ...
    numel(t)==n && numel(q)==n && numel(ok)==n,'AEFC:HMACShape','Packet channel fields have inconsistent lengths');
assert(all(isfinite(v)) && all(isfinite(t)) && all(isfinite(q)) && ...
    all(q>=0) && all(q==floor(q)),'AEFC:HMACNumeric','Invalid packet numeric field');
if ischar(key) || isstring(key)
    keyBytes=uint8(unicode2native(char(key),'UTF-8'));
else
    keyBytes=uint8(key(:));
end
assert(numel(keyBytes)>=16,'AEFC:HMACKey','HMAC key must contain at least 128 bits');
[sortedIds,order]=sort(ids);
assert(numel(unique(sortedIds))==n,'AEFC:HMACDuplicateChannel','Duplicate channel IDs');
parts=cell(n+2,1);
parts{1}=['AEFC-MEASUREMENT-PACKET-V1|' char(packet.contract_id)];
parts{2}=['contract|' contractId];
for j=1:n
    i=order(j);
    fields={ids{i},src{i},num2hex(v(i)),num2hex(t(i)),sprintf('%.0f',q(i)), ...
        sprintf('%d',double(ok(i))),cal{i}};
    for z=1:numel(fields)
        assert(~contains(fields{z},'|') && ~contains(fields{z},sprintf('\n')), ...
            'AEFC:HMACDelimiter','Packet text field contains a reserved delimiter');
    end
    parts{j+2}=strjoin(fields,'|');
end
payload=uint8(unicode2native(strjoin(parts,sprintf('\n')),'UTF-8'));
mac=javax.crypto.Mac.getInstance('HmacSHA256');
keySpec=javax.crypto.spec.SecretKeySpec(typecast(keyBytes(:),'int8'),'HmacSHA256');
mac.init(keySpec);
raw=mac.doFinal(typecast(payload(:),'int8'));
tagBytes=uint8(raw);
tagHex=lower(reshape(dec2hex(tagBytes,2).',1,[]));
end

function out=toCellText(x)
if ischar(x),out={x};return;end
if isstring(x),out=cellstr(x(:));return;end
if iscell(x)
    out=cell(size(x));
    for k=1:numel(x)
        if ischar(x{k}),out{k}=x{k};elseif isstring(x{k})&&isscalar(x{k}),out{k}=char(x{k});else,error('AEFC:HMACText','Text field must contain character vectors');end
    end
    out=out(:);return;
end
error('AEFC:HMACText','Unsupported text field type');
end
