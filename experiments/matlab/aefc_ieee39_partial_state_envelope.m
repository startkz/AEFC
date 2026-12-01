function partial = aefc_ieee39_partial_state_envelope(snapshot,contract)
% Convert an accepted trusted measurement snapshot into an explicitly
% PARTIAL observed-state interval envelope. This does not propagate hidden
% states, close the IEEE39 DAE, or authorize physical control.
partial=struct('valid',false,'contract_id','','generator',struct([]), ...
 'bus16_voltage',struct(),'b16_b17_current',struct(), ...
 'channel_count',0,'generator_count',0, ...
 'full_network_coverage_verified',false, ...
 'observer_state_propagation_verified',false, ...
 'actuation_authorized',false, ...
 'proof_scope','PARTIAL DIRECT-MEASUREMENT INTERVAL ENVELOPE ONLY');
if ~isstruct(snapshot) || ~isfield(snapshot,'valid') || ~logical(snapshot.valid) || ...
   ~isstruct(contract) || ~isfield(contract,'channels') || ...
   ~isfield(snapshot,'contract_id') || ...
   ~strcmp(char(snapshot.contract_id),char(contract.contract_id))
    return;
end
rawChannels=contract.channels;
if iscell(rawChannels),channels=rawChannels(:);else,channels=num2cell(rawChannels(:));end
ids=toCellText(snapshot.channel_id);n=numel(ids);
v=double(snapshot.center(:));lo=double(snapshot.lower(:));hi=double(snapshot.upper(:));
if n~=36 || numel(v)~=n || numel(lo)~=n || numel(hi)~=n || ...
        numel(channels)~=n || any(~isfinite([v;lo;hi])) || ...
        any(lo>v) || any(v>hi)
    return;
end
contractIds=cell(n,1);
for k=1:n,contractIds{k}=char(channels{k}.channel_id);end
if ~isequal(ids(:),contractIds(:)),return;end
gen=struct('name',{},'bus',{},'rotor_speed',{},'terminal_voltage',{}, ...
 'rotor_electrical_angle',{},'relative_rotor_angle',{});
gNames={'Gen1','Gen2','Gen3','Gen4','Gen5','Gen6','Gen7','Gen8','Gen9','Gen10'};
buses={'Bus39','Bus31','Bus32','Bus33','Bus34','Bus35','Bus36','Bus37','Bus38','Bus30'};
for g=1:10
 prefix=lower(gNames{g});
 iw=find(strcmp(ids,[prefix '.rotor_speed']),1);
 iv=find(strcmp(ids,[prefix '.terminal_voltage']),1);
 id=find(strcmp(ids,[prefix '.rotor_electrical_angle']),1);
 if isempty(iw)||isempty(iv)||isempty(id),return;end
 gen(g).name=gNames{g};gen(g).bus=buses{g}; %#ok<AGROW>
 gen(g).rotor_speed=interval(v(iw),lo(iw),hi(iw),channels{iw}.unit);
 gen(g).terminal_voltage=interval(v(iv),lo(iv),hi(iv),channels{iv}.unit);
 gen(g).rotor_electrical_angle=interval(v(id),lo(id),hi(id),channels{id}.unit);
 if g==1
  gen(g).relative_rotor_angle=interval(0,0,0,contract.channels(id).unit);
 else
  ref=find(strcmp(ids,'gen1.rotor_electrical_angle'),1);
  relCenter=v(id)-v(ref);
  relLower=lo(id)-hi(ref);
  relUpper=hi(id)-lo(ref);
  gen(g).relative_rotor_angle=interval(relCenter,relLower,relUpper,contract.channels(id).unit);
 end
end
busV=repmat(struct('phase','','center',0,'lower',0,'upper',0,'unit',''),3,1);
lineI=busV;
phases={'A','B','C'};
for k=1:3
 id=sprintf('bus16_1.voltage.phase_%s',lower(phases{k}));
 ix=find(strcmp(ids,id),1);if isempty(ix),return;end
 busV(k).center=v(ix);busV(k).lower=lo(ix);busV(k).upper=hi(ix);
 busV(k).unit=safeText(channels{ix}.unit);busV(k).phase=phases{k};
 id=sprintf('line_b16_b17.current.phase_%s',lower(phases{k}));
 ix=find(strcmp(ids,id),1);if isempty(ix),return;end
 lineI(k).center=v(ix);lineI(k).lower=lo(ix);lineI(k).upper=hi(ix);
 lineI(k).unit=safeText(contract.channels(ix).unit);lineI(k).phase=phases{k};
end
partial.valid=true;
partial.contract_id=char(contract.contract_id);
partial.generator=gen;
partial.bus16_voltage=busV;
partial.b16_b17_current=lineI;
partial.channel_count=n;
partial.generator_count=10;
partial.full_network_coverage_verified=false;
partial.observer_state_propagation_verified=false;
partial.actuation_authorized=false;
partial.unobserved_required_variables={ ...
 'all non-Bus16 bus voltages','all non-B16-B17 line terminal currents', ...
 'all transformer winding currents','branch P/Q and thermal loading', ...
 'generator electrical/mechanical power','governor and exciter internal states', ...
 'load dynamic states','network algebraic variables and DAE consistency'};
partial.interpretation=['The snapshot is a bounded interval representation of 36 directly measured channels. ' ...
 'Relative rotor angles use outward interval subtraction. No hidden state is inferred, no full-network DAE ' ...
 'coverage is claimed, and no actuator authorization is produced.'];
end

function x=interval(c,l,u,unit)
x=struct('center',double(c),'lower',double(l),'upper',double(u),'unit',safeText(unit));
end
function out=toCellText(x)
if ischar(x),out={x};elseif isstring(x),out=cellstr(x(:));elseif iscell(x)
 out=cell(size(x));for k=1:numel(x),out{k}=char(x{k});end;out=out(:);
else,error('AEFC:PartialEnvelopeText','Unsupported channel ID type');end
end
function x=safeText(v)
if ischar(v),x=v;elseif isstring(v),x=char(v);elseif isempty(v),x='UNRESOLVED';else,x=char(v);end
end
