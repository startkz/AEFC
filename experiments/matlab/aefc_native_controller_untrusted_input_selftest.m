function aefc_native_controller_untrusted_input_selftest
% The native strict controller must not learn from raw measurements until
% the trusted gateway is connected and the full-state certificate is valid.
ctrl=AEFCNativeController;
ctrl.ExploratoryMode=false;
canOverride=true;
try,ctrl.TrustedMeasurementInputConnected=true;catch,canOverride=false;end
assert(~canOverride,'AEFC:ControllerTrustTest','The strict gateway guard must not be externally overrideable');
ctrl.MethodCode=1;
[u1,d1]=step(ctrl,zeros(4,1),zeros(67,1));
[u2,d2]=step(ctrl,ones(4,1),ones(67,1));
assert(all(u1==0)&&all(u2==0),'AEFC:ControllerTrustTest','Strict mode must return zero additional Pref');
assert(d1(8)<=0 && d2(8)<=0,'AEFC:ControllerTrustTest','Missing trust certificate must be visible in diagnostics');
assert(d1(10)==0 && d2(10)==0,'AEFC:ControllerTrustTest','Raw measurements must not update the actor');
assert(d1(14)==0 && d2(14)==0,'AEFC:ControllerTrustTest','No action may be released');
assert(abs(d1(5)-d2(5))<=1e-12,'AEFC:ControllerTrustTest','Actor parameters changed on rejected raw measurements');
release(ctrl);
fprintf('NATIVE CONTROLLER UNTRUSTED-INPUT SELFTEST PASS: strict mode does not learn or release action before gateway certification.\\n');
end
