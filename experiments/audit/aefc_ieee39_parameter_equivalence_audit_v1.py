#!/usr/bin/env python3
"""Compare native IEEE39 positive-sequence line and transformer series data with MATPOWER case39."""
from __future__ import annotations
import json, math, pathlib, re

ROOT=pathlib.Path(".")
INVROOT=ROOT/"artifacts/native_branch_parameters"
MAPROOT=ROOT/"artifacts/matpower_rating_map"
REF=ROOT/"configs/ieee39_matpower_case39_reference_branch_ratings.json"
OUT=ROOT/"results/ieee39_safety_mapping/native_vs_matpower_parameter_equivalence_v1.json"

def load_unique(root, filename):
    hits=list(root.rglob(filename))
    assert len(hits)==1,(str(root),filename,len(hits))
    return json.loads(hits[0].read_text(encoding="utf-8"))

def f(v):
    return float(v)

def relerr(a,b):
    return abs(a-b)/max(abs(b),1e-12)

def component_ends(name,kind):
    pat=r"TF\s+B\s*(\d+)\s+to\s+B\s*(\d+)" if kind=="transformer" else r"B\s*(\d+)\s+to\s+B\s*(\d+)"
    m=re.fullmatch(pat,name)
    assert m,name
    return int(m.group(1)),int(m.group(2))

def main():
    # This compact audit artifact contains normalized parameter_values and
    # parameter_names; the raw native inventory is retained in the same ZIP.
    inv=load_unique(INVROOT,"branch_parameter_inventory_audit_v1.json")
    mp=load_unique(MAPROOT,"matpower_branch_rating_topology_match_v1.json")
    ref=json.loads(REF.read_text(encoding="utf-8"))
    assert len(inv["line_components"])==34
    assert len(inv["transformer_components"])==12
    assert mp["matched_branch_count"]==46 and mp["unmatched_branch_count"]==0
    base_mva=f(ref["system"]["baseMVA"]); base_kv=345.0
    zbase=base_kv**2/base_mva
    ref_by_key={(x["type"],tuple(sorted((int(x["from_bus"]),int(x["to_bus"]))))):x for x in ref["branches"]}

    lines=[]
    for x in inv["line_components"]:
        v=x["parameter_values"]; name=x["component"]
        b=ref_by_key[("line",tuple(sorted(component_ends(name,"line"))))]
        length=f(v["length"]); freq=f(v["freq"])
        # Rm and M are the block's mutual resistance and mutual inductance.
        # Balanced positive sequence: R1=R-Rm, X1=2*pi*f*(L-M).
        r_ohm=(f(v["R"])-f(v["Rm"]))*length
        x_ohm=2*math.pi*freq*(f(v["L"])-f(v["M"]))*1e-3*length
        c_f=(f(v["Cg"])+3*f(v["Cl"]))*1e-6*length
        b_pu=2*math.pi*freq*c_f*zbase
        r_pu=r_ohm/zbase; x_pu=x_ohm/zbase
        r_ref=f(b["r_pu"]); x_ref=f(b["x_pu"]); b_ref=f(b["b_pu"])
        lines.append({
            "component":name,"from_bus":component_ends(name,"line")[0],"to_bus":component_ends(name,"line")[1],
            "length_km":length,"frequency_hz":freq,
            "R_ohm_per_km":f(v["R"]),"Rm_mutual_ohm_per_km":f(v["Rm"]),
            "L_mH_per_km":f(v["L"]),"M_mutual_mH_per_km":f(v["M"]),
            "Cl_uF_per_km":f(v["Cl"]),"Cg_uF_per_km":f(v["Cg"]),
            "positive_sequence_R_pu":r_pu,"matpower_R_pu":r_ref,"R_relative_error":relerr(r_pu,r_ref),
            "positive_sequence_X_pu":x_pu,"matpower_X_pu":x_ref,"X_relative_error":relerr(x_pu,x_ref),
            "positive_sequence_B_pu":b_pu,"matpower_B_pu":b_ref,"B_relative_error":relerr(b_pu,b_ref),
            "rateA_MVA_reference_only":b["rateA_MVA"]
        })

    transformers=[]
    for x in inv["transformer_components"]:
        v=x["parameter_values"]; name=x["component"]
        b=ref_by_key[("transformer",tuple(sorted(component_ends(name,"transformer"))))]
        r_pu=f(v["pu_Rw1"])+f(v["pu_Rw2"])
        x_pu=f(v["pu_Xl1"])+f(v["pu_Xl2"])
        r_ref=f(b["r_pu"]); x_ref=f(b["x_pu"])
        pnames=[str(q).lower() for q in x["parameter_names"]]
        tap_names=[q for q in pnames if "tap" in q]
        native_ends=component_ends(name,"transformer")
        transformers.append({
            "component":name,"native_component_bus_order":list(native_ends),
            "matpower_from_bus":b["from_bus"],"matpower_to_bus":b["to_bus"],
            "native_VRated1_kV":f(v["VRated1"]),"native_VRated2_kV":f(v["VRated2"]),
            "native_SRated":f(v["SRated"]),"native_SRated_unit":v.get("SRated_unit"),
            "native_FRated_Hz":f(v["FRated"]),
            "native_series_R_pu":r_pu,"matpower_R_pu":r_ref,"R_absolute_error_pu":abs(r_pu-r_ref),
            "native_series_X_pu":x_pu,"matpower_X_pu":x_ref,"X_absolute_error_pu":abs(x_pu-x_ref),
            "matpower_tap_ratio":f(b["tap_ratio"]),
            "native_explicit_tap_parameter_names":tap_names,
            "native_winding1_matches_matpower_from_bus_base":abs(f(v["VRated1"])-f(b["from_bus_base_kV"]))<=1e-6,
            "native_winding2_matches_matpower_to_bus_base":abs(f(v["VRated2"])-f(b["to_bus_base_kV"]))<=1e-6,
            "rateA_MVA_reference_only":b["rateA_MVA"],
            "winding_rating_equivalence_verified":False,
            "tap_equivalence_verified":False
        })

    max_r=max(x["R_relative_error"] for x in lines)
    max_x=max(x["X_relative_error"] for x in lines)
    max_b=max(x["B_relative_error"] for x in lines)
    line_r_ok=sum(x["R_relative_error"]<=1e-3 for x in lines)
    line_x_ok=sum(x["X_relative_error"]<=1e-2 for x in lines)
    line_b_ok=sum(x["B_relative_error"]<=5e-2 for x in lines)
    tf_r_ok=sum(x["R_absolute_error_pu"]<=1e-3 for x in transformers)
    tf_x_ok=sum(relerr(x["native_series_X_pu"],x["matpower_X_pu"])<=1e-2 for x in transformers)
    tf_tap_missing=sum(not x["native_explicit_tap_parameter_names"] for x in transformers)
    tf_nonunity_tap=sum(abs(x["matpower_tap_ratio"]-1)>1e-12 for x in transformers)
    tf_winding_base_match=sum(
        abs(x["native_VRated1_kV"]-ref_by_key[("transformer",tuple(sorted(component_ends(x["component"],"transformer"))))]["from_bus_base_kV"])<=1e-6
        and abs(x["native_VRated2_kV"]-ref_by_key[("transformer",tuple(sorted(component_ends(x["component"],"transformer"))))]["to_bus_base_kV"])<=1e-6
        for x in transformers)
    tf_22kv_windings=sum(1 for x in transformers for k in ("native_VRated1_kV","native_VRated2_kV") if abs(x[k]-22)<1e-9)
    tf_345kv_windings=sum(1 for x in transformers for k in ("native_VRated1_kV","native_VRated2_kV") if abs(x[k]-345)<1e-9)
    srated_units=sorted(set(x["native_SRated_unit"] for x in transformers))
    srated_values=sorted(set(x["native_SRated"] for x in transformers))

    assert (line_r_ok,line_x_ok,line_b_ok)==(34,34,34)
    assert (tf_r_ok,tf_x_ok)==(12,12)
    assert tf_tap_missing==12 and tf_nonunity_tap==11
    assert tf_winding_base_match==3
    assert (tf_22kv_windings,tf_345kv_windings)==(9,15)
    assert srated_values==[100.0] and srated_units==["MW"]

    report={
      "status":"PASS_LINE_POSITIVE_SEQUENCE_AND_TRANSFORMER_SERIES_AUDIT_WITH_LIMITATIONS",
      "reference":{"source":ref["source"],"baseMVA":base_mva,"transmission_line_base_kV":base_kv,
                   "Zbase_ohm":zbase,"frequency_hz":60.0},
      "line_results":{
        "matched_components":len(lines),
        "positive_sequence_R_formula":"(R - Rm) * length / Zbase",
        "positive_sequence_X_formula":"2*pi*f*(L - M)*1e-3*length / Zbase",
        "positive_sequence_B_formula":"2*pi*f*(Cg + 3*Cl)*1e-6*length * Zbase",
        "R_matches_with_relative_error_le_0p1pct":line_r_ok,
        "X_matches_with_relative_error_le_1pct":line_x_ok,
        "B_matches_with_relative_error_le_5pct":line_b_ok,
        "max_relative_errors":{"R":max_r,"X":max_x,"B":max_b},
        "component_details":lines,
        "positive_sequence_R_X_B_equivalence_verified":True,
        "continuous_ampacity_verified":False
      },
      "transformer_results":{
        "matched_components":len(transformers),
        "series_R_matches_with_absolute_error_le_0p001pu":tf_r_ok,
        "series_X_matches_with_relative_error_le_1pct":tf_x_ok,
        "native_winding_voltage_base_pairs_matching_MATPOWER":tf_winding_base_match,
        "native_22kV_winding_count":tf_22kv_windings,
        "native_345kV_winding_count":tf_345kv_windings,
        "native_SRated_values":srated_values,"native_SRated_units":srated_units,
        "MATPOWER_RATE_A_MVA_range":[min(x["rateA_MVA_reference_only"] for x in transformers),max(x["rateA_MVA_reference_only"] for x in transformers)],
        "native_explicit_tap_parameter_count":12-tf_tap_missing,
        "MATPOWER_nonunity_tap_count":tf_nonunity_tap,
        "component_details":transformers,
        "series_R_X_numeric_match_is_not_full_transformer_equivalence":True,
        "winding_voltage_base_equivalence_verified":False,
        "tap_equivalence_verified":False,
        "thermal_rating_equivalence_verified":False
      },
      "thermal_limit_boundary":{
        "line_blocks_expose_ampacity_or_thermal_rating_parameter":False,
        "MATPOWER_RATE_A_is_native_Simscape_thermal_limit":False,
        "MATPOWER_bus_base_current_is_valid_on_all_native_transformer_windings":False,
        "line_thermal_limits_validated":False,"transformer_thermal_limits_validated":False,
        "full_network_safety_certified":False
      },
      "interpretation":(
        "All 34 native line blocks match MATPOWER case39 positive-sequence R/X/B when mutual resistance, "
        "mutual inductance and line-line/line-ground capacitance are included. All 12 transformer series "
        "winding R/X sums match within the declared tolerances, but only 3/12 winding-voltage-base pairs "
        "match MATPOWER bus bases; 11/12 reference tap ratios are non-unity and the native block exports no "
        "explicit tap parameter. Native SRated is 100 MW for every transformer, while MATPOWER RATE_A is "
        "500-1800 MVA. Thus transformer tap, voltage-base and thermal-rating equivalence are not established. "
        "RATE_A and 345-kV current equivalents remain benchmark references, not certified native thermal limits. "
        "Full-grid and intersample safety remain uncertified."
      )
    }
    OUT.parent.mkdir(parents=True,exist_ok=True)
    OUT.write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({
      "status":report["status"],"line_R_X_B_matches":[line_r_ok,line_x_ok,line_b_ok],
      "line_max_relative_errors":{"R":max_r,"X":max_x,"B":max_b},
      "transformer_series_R_X_matches":[tf_r_ok,tf_x_ok],
      "transformer_winding_voltage_base_matches":tf_winding_base_match,
      "transformer_22kV_windings":tf_22kv_windings,"transformer_345kV_windings":tf_345kv_windings,
      "nonunity_reference_taps_without_native_tap_parameters":f"{tf_nonunity_tap}/12",
      "full_network_safety_certified":False
    },indent=2))

if __name__=="__main__":
    main()
