function gain=aefc_ieee39_sqrt_linearization_v1(BlockData)
% Exact real-domain Jacobian for y=sqrt(u), used only on a disposable
% analysis copy. Nonpositive inputs are logged and assigned a diagnostic
% placeholder; the caller rejects any result containing such a placeholder.
u=[];
try
    u=double(BlockData.Inputs(1).Values(:));
catch
end
finiteInput=~isempty(u)&&isreal(u)&&all(isfinite(u));
positiveInput=finiteInput&&all(u>0);
if finiteInput
    inputMin=min(u);
else
    inputMin=-1;
end
jacobianValid=positiveInput && numel(u)==1 && BlockData.nu==1 && BlockData.ny==1;
if jacobianValid
    gain=1/(2*sqrt(u));
else
    % Diagnostic only. The caller checks the JSONL record and never accepts
    % a state-space result that used this placeholder.
    gain=0;
end
entry=struct('block',char(BlockData.BlockName), ...
    'input_values_text',mat2str(u,17), ...
    'input_all_finite',logical(finiteInput), ...
    'input_all_positive',logical(positiveInput), ...
    'jacobian_valid',logical(jacobianValid), ...
    'input_min',inputMin, ...
    'gain_text',mat2str(gain,17));
path=fullfile(pwd,'results','ieee39_state_mapping_v1', ...
    'sqrt_block_linearization_diagnostics_v1.jsonl');
fid=fopen(path,'a');
assert(fid>0,'AEFC:SqrtDiagnosticIO','Cannot append Sqrt diagnostic record: %s',path);
c=onCleanup(@()fclose(fid)); %#ok<NASGU>
fwrite(fid,jsonencode(entry),'char');
fwrite(fid,sprintf('\n'),'char');
end
