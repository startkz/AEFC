classdef AEFCTrustedMeasurementGateway < matlab.System
% Online Simulink wrapper for the atomic HMAC/freshness measurement gateway.
% The HMAC key is read from an environment variable and is never serialized.
% Until the channel contract is independently verified, outputs are invalid
% with unbounded intervals, forcing downstream robust checks to reject.
properties(Nontunable)
    ContractPath = 'configs/ieee39_trusted_measurement_contract_v1.json'
    ChannelCount = 36
    HmacKeyEnvironmentVariable = 'AEFC_MEASUREMENT_HMAC_KEY_HEX'
end
properties(Access=private)
    contract
    memory
    authKey
end
methods(Access=protected)
    function setupImpl(obj,~,~,~,~,~,~,~,~)
        obj.loadContractAndKey();
        obj.memory=[];
    end
    function resetImpl(obj)
        obj.memory=[];
    end
    function [center,lower,upper,status] = stepImpl(obj,rawValues,timestamps, ...
            sequences,validMask,sourceCodes,calibrationCodes,authTagBytes,now_s)
        obj.ensureLoaded();
        n=double(obj.ChannelCount);
        rawValues=double(rawValues(:));timestamps=double(timestamps(:));
        sequences=double(sequences(:));validRaw=double(validMask(:));
        sourceCodes=double(sourceCodes(:));calibrationCodes=double(calibrationCodes(:));
        if numel(rawValues)~=n || numel(timestamps)~=n || numel(sequences)~=n || ...
           numel(validRaw)~=n || numel(sourceCodes)~=n || numel(calibrationCodes)~=n || ...
           any(~isfinite([rawValues;timestamps;sequences;validRaw;sourceCodes;calibrationCodes])) || ...
           any(validRaw~=0 & validRaw~=1)
            center=zeros(n,1);lower=-inf(n,1);upper=inf(n,1);
            status=[-11;0;0;0;0;0;0;0];return;
        end
        validMask=logical(validRaw);
        channels=obj.contract.channels;
        packet.channel_id=cell(n,1);packet.source_id=cell(n,1);
        packet.calibration_id=cell(n,1);
        for k=1:n
            packet.channel_id{k}=char(channels{k}.channel_id);
            if isfield(channels{k},'source_code') && ...
                    isnumeric(channels{k}.source_code) && isscalar(channels{k}.source_code) && ...
                    isfinite(channels{k}.source_code) && sourceCodes(k)==double(channels{k}.source_code)
                packet.source_id{k}=char(channels{k}.source_id);
            else
                packet.source_id{k}=sprintf('UNEXPECTED_SOURCE_CODE_%.0f',sourceCodes(k));
            end
            if isfield(channels{k},'calibration_code') && ...
                    isnumeric(channels{k}.calibration_code) && isscalar(channels{k}.calibration_code) && ...
                    isfinite(channels{k}.calibration_code) && calibrationCodes(k)==double(channels{k}.calibration_code)
                packet.calibration_id{k}=char(channels{k}.calibration_id);
            else
                packet.calibration_id{k}=sprintf('UNEXPECTED_CALIBRATION_CODE_%.0f',calibrationCodes(k));
            end
        end
        packet.contract_id=char(obj.contract.contract_id);
        packet.value=rawValues;packet.timestamp_s=timestamps;
        packet.sequence=sequences;packet.valid=validMask;
        if numel(authTagBytes)==32 && all(isfinite(double(authTagBytes(:)))) && ...
                all(double(authTagBytes(:))>=0 & double(authTagBytes(:))<=255)
            b=uint8(round(double(authTagBytes(:))));
            tagHex=reshape(dec2hex(b,2).',1,[]);
            upperHex=tagHex>='A' & tagHex<='F';
            tagHex(upperHex)=char(double(tagHex(upperHex))+32);
            packet.auth_tag=tagHex;
        else
            packet.auth_tag='';
        end
        [snap,obj.memory,d]=aefc_trusted_measurement_gateway( ...
            packet,obj.memory,obj.contract,double(now_s),obj.authKey);
        if snap.valid
            center=snap.center;lower=snap.lower;upper=snap.upper;
        else
            center=zeros(n,1);lower=-inf(n,1);upper=inf(n,1);
        end
        status=[double(d.status);double(d.accepted);double(d.hmac_verified); ...
            double(d.freshness_verified);double(d.replay_verified); ...
            double(d.calibration_verified);double(d.error_bounds_verified); ...
            double(d.accepted_channel_count)];
    end
    function [a,b,c,d]=getOutputSizeImpl(obj)
        n=double(obj.ChannelCount);
        a=[n 1];b=[n 1];c=[n 1];d=[8 1];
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
        obj.ensureLoaded();
        sts=createSampleTime(obj,'Type','Discrete', ...
            'SampleTime',double(obj.contract.sample_time_s));
    end
    function s=saveObjectImpl(obj)
        s=saveObjectImpl@matlab.System(obj);
        s.contract=obj.contract;s.memory=obj.memory;
        % Deliberately do not serialize obj.authKey.
    end
    function loadObjectImpl(obj,s,wasLocked)
        if isfield(s,'contract'),obj.contract=s.contract;end
        if isfield(s,'memory'),obj.memory=s.memory;end
        obj.authKey=[];
        loadObjectImpl@matlab.System(obj,s,wasLocked);
        obj.loadKeyOnly();
    end
end
methods(Access=private)
    function ensureLoaded(obj)
        if isempty(obj.contract),obj.loadContractAndKey();end
        if isempty(obj.authKey),obj.loadKeyOnly();end
    end
    function loadContractAndKey(obj)
        obj.contract=jsondecode(fileread(obj.ContractPath));
        rawChannels=obj.contract.channels;
        if iscell(rawChannels),obj.contract.channels=rawChannels(:);else,obj.contract.channels=num2cell(rawChannels(:));end
        assert(numel(obj.contract.channels)==double(obj.ChannelCount), ...
            'AEFC:TrustedGatewayChannelCount','Contract channel count does not match ChannelCount');
        obj.memory=[];
        obj.loadKeyOnly();
    end
    function loadKeyOnly(obj)
        hex=getenv(char(obj.HmacKeyEnvironmentVariable));
        obj.authKey=[];
        if isempty(hex) || mod(numel(hex),2)~=0,return;end
        if isempty(regexp(hex,'^[0-9A-Fa-f]+$','once')),return;end
        pairs=reshape(hex,2,[])';
        obj.authKey=uint8(hex2dec(pairs));
        if numel(obj.authKey)<16,obj.authKey=[];end
    end
end
end
