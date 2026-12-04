function aefc_trusted_measurement_gateway_block_selftest
% The committed IEEE39 contract is intentionally unverified. The Simulink
% wrapper must therefore output invalid status and unbounded intervals.
gw=AEFCTrustedMeasurementGateway;
n=36;
raw=ones(n,1);ts=0.1*ones(n,1);seq=ones(n,1);
valid=ones(n,1);src=zeros(n,1);cal=zeros(n,1);
tag=zeros(32,1);now=0.1;
[center,lower,upper,status]=step(gw,raw,ts,seq,valid,src,cal,tag,now);
assert(status(1)==-10 && status(2)==0);
assert(all(center==0) && all(isinf(lower)&lower<0) && all(isinf(upper)&upper>0));
assert(status(8)==0);
release(gw);
fprintf('SIMULINK TRUSTED MEASUREMENT GATEWAY BLOCK SELFTEST PASS: unverified contract fails closed with unbounded intervals.\\n');
end
