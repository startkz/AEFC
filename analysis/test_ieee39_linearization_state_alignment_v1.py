#!/usr/bin/env python3
import json
from pathlib import Path
p=Path("results/ieee39_safety_mapping/linearization_state_alignment_audit_v1.json")
d=json.loads(p.read_text(encoding="utf-8"))
assert d["xout_inventory_entries"]==201
assert d["xout_estimated_scalar_components"]==976
assert len(d["linearization_attempts"])==2
expected={0.1:(338,271,67),0.35:(325,258,67)}
for a in d["linearization_attempts"]:
    n,g,m=expected[round(a["time_s"],2)]
    assert a["state_dimension"]==n,a
    assert a["generic_STATE_1_coordinate_count"]==g,a
    assert a["exact_block_path_name_match_count"]==m,a
    assert a["unmatched_named_path_state_count"]==0,a
assert d["state_coordinate_alignment_verified"] is False
assert d["full_physical_state_alignment_verified"] is False
assert d["full_state_observability_verified"] is False
assert d["full_network_safety_certified"] is False
print(json.dumps({
 "status":d["status"],
 "xout_entries":d["xout_inventory_entries"],
 "xout_scalar_components":d["xout_estimated_scalar_components"],
 "attempts":d["linearization_attempts"],
 "state_coordinate_alignment_verified":False
},indent=2))
