classdef AEFCIEEE39PartialStateMonitor < matlab.System
% Online partial observed-state envelope formatter.
% Input is the 36-channel accepted gateway snapshot. Outputs 46 direct
% measured/derived interval components; no hidden states are estimated.
properties(Nontunable)
    ContractPath = 'configs/ieee39_trusted_measurement_contract_v1.json'
    ChannelCount = 36
    OutputDimension = 46
end
properties(Access=private)
    contract
end
methods(Access=protected)
    function setupImpl(obj,~,~,~,~)
        obj.contract=jsondecode(fileread(obj.ContractPath));
        rawChannels=obj.contract.channels;
        if iscell(rawChannels),obj.contract.channels=rawChannels(:);else,obj.contract.channels=num2cell(rawChannels(:));end
        assert(numel(obj.contract.channels)==double(obj.ChannelCount), ...
            'AEFC:PartialMonitorContract','Partial monitor channel count mismatch');
    end
    function [center,lower,upper,status]=stepImpl(obj,inCenter,inLower,inUpper,gatewayStatus)
        if isempty(obj.contract)
            obj.contract=jsondecode(fileread(obj.ContractPath));
            rawChannels=obj.contract.channels;
            if iscell(rawChannels),obj.contract.channels=rawChannels(:);else,obj.contract.channels=num2cell(rawChannels(:));end
        end
        n=double(obj.ChannelCount);m=double(obj.OutputDimension);
        inCenter=double(inCenter(:));inLower=double(inLower(:));inUpper=double(inUpper(:));
        gatewayStatus=double(gatewayStatus(:));
        if numel(inCenter)~=n || numel(inLower)~=n || numel(inUpper)~=n || ...
                numel(gatewayStatus)<2 || gatewayStatus(1)~=1 || gatewayStatus(2)~=1 || ...
                any(~isfinite([inCenter;inLower;inUpper])) || ...
                any(inLower>inCenter) || any(inCenter>inUpper)
            center=zeros(m,1);lower=-inf(m,1);upper=inf(m,1);
            status=[0;n;10;0;0;0];return;
        end
        ids=cell(n,1);
        for k=1:n,ids{k}=char(obj.contract.channels{k}.channel_id);end
        snap=struct('valid',true,'contract_id',char(obj.contract.contract_id), ...
            'channel_id',{ids},'center',inCenter,'lower',inLower,'upper',inUpper, ...
            'full_network_coverage_verified',false,'actuation_authorized',false);
        p=aefc_ieee39_partial_state_envelope(snap,obj.contract);
        if ~p.valid
            center=zeros(m,1);lower=-inf(m,1);upper=inf(m,1);
            status=[0;n;10;0;0;0];return;
        end
        center=zeros(m,1);lower=zeros(m,1);upper=zeros(m,1);
        for g=1:10
            center(g)=p.generator(g).rotor_speed.center;
            lower(g)=p.generator(g).rotor_speed.lower;
            upper(g)=p.generator(g).rotor_speed.upper;
            center(10+g)=p.generator(g).terminal_voltage.center;
            lower(10+g)=p.generator(g).terminal_voltage.lower;
            upper(10+g)=p.generator(g).terminal_voltage.upper;
            center(20+g)=p.generator(g).rotor_electrical_angle.center;
            lower(20+g)=p.generator(g).rotor_electrical_angle.lower;
            upper(20+g)=p.generator(g).rotor_electrical_angle.upper;
            center(30+g)=p.generator(g).relative_rotor_angle.center;
            lower(30+g)=p.generator(g).relative_rotor_angle.lower;
            upper(30+g)=p.generator(g).relative_rotor_angle.upper;
        end
        for k=1:3
            center(40+k)=p.bus16_voltage(k).center;
            lower(40+k)=p.bus16_voltage(k).lower;
            upper(40+k)=p.bus16_voltage(k).upper;
            center(43+k)=p.b16_b17_current(k).center;
            lower(43+k)=p.b16_b17_current(k).lower;
            upper(43+k)=p.b16_b17_current(k).upper;
        end
        status=[1;n;10;0;0;0]; % full-state, propagation, actuation remain false
    end
    function [a,b,c,d]=getOutputSizeImpl(obj)
        m=double(obj.OutputDimension);
        a=[m 1];b=[m 1];c=[m 1];d=[6 1];
    end
    function [a,b,c,d]=getOutputDataTypeImpl(~)
        a='double';b='double';c='double';d='double';
    end
    function [a,b,c,d]=isOutputComplexImpl(~)
        a=false;b=false;c=false;d=false;
    end
    function [a,b,c,d]=isOutputFixedSizeImpl(~)
        a=true;b=true;c=true;d=true;
    end
    function sts=getSampleTimeImpl(obj)
        if isempty(obj.contract),obj.contract=jsondecode(fileread(obj.ContractPath));end
        sts=createSampleTime(obj,'Type','Discrete', ...
            'SampleTime',double(obj.contract.sample_time_s));
    end
    function s=saveObjectImpl(obj)
        s=saveObjectImpl@matlab.System(obj);
        s.contract=obj.contract;
    end
    function loadObjectImpl(obj,s,wasLocked)
        if isfield(s,'contract'),obj.contract=s.contract;end
        loadObjectImpl@matlab.System(obj,s,wasLocked);
    end
end
end
