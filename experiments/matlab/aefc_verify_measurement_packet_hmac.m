function ok = aefc_verify_measurement_packet_hmac(packet,key)
% Constant-time comparison of a packet HMAC-SHA256 tag.
ok=false;
if ~isstruct(packet) || ~isfield(packet,'auth_tag'),return;end
try
    expected=aefc_measurement_packet_hmac(packet,key);
    supplied=lower(char(packet.auth_tag));
    if numel(expected)~=numel(supplied),return;end
    a=uint8(expected);b=uint8(supplied);diff=uint8(0);
    for k=1:numel(a)
        diff=bitor(diff,bitxor(a(k),b(k)));
    end
    ok=(diff==0);
catch
    ok=false;
end
end
