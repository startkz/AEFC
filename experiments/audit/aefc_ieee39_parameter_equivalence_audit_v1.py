#!/usr/bin/env python3
"""Compare native IEEE39 line/transformer parameters with MATPOWER case39."""
from __future__ import annotations
import json, math, pathlib, re

ROOT=pathlib.Path(".")
INVROOT=ROOT/"artifacts/native_branch_parameters"
MAPROOT=ROOT/"artifacts/matpower_rating_map"
OUT=ROOT/"results/ieee39_safety_mapping/native_vs_matpower_parameter_equivalence_v1.json"

def load_unique(root, filename):
    hits=list(root.rglob(filename))
    assert len(hits)==1,(str(root),filename,len(hits))
    return json.loads(hits[0].read_text(encoding="utf-8"))

def f(v):
    return float(v)

def relerr(a,b):
    return abs(a-b)/max(abs(b),1e-12)

def component_ends(name, kind):
    pat=r"TF\s+B\s*(\d+)\s+to\s+B\s*(\d+)" if kind=="transformer" else r"B\s*(\d+)\s+to\s+B\s*(\d+)"
    m=re.fullmatch(pat,name)
    assert m,name
    return int(m.group(1)),int(m.group(2))

def main():
    inv=load_unique(INVROOT,"native_ieee39_branch_parameter_inventory_v1.json")
    mp=load_unique(MAPROOT,"matpower_branch_rating_topology_match_v1.json")
    assert inv["line_component_count"]==34
    assert inv["transformer_component_count"]==12
    assert mp["matched_branch_count"]==46
    assert mp["unmatched_branch_count"]==0
    base_mva=f(mp["baseMVA"])
    base_kv=345.0
    zbase=base_kv**2/base_mva

    mapped={(x["type"],x["native_component"]):x for x in mp["branch_mappings"]}
    lines=[]
    for x in inv["line_components"]:
        v=x["parameter_values"]; name=x["name"]
        b=mapped[("line",name)]
        length=f(v["length"]); freq=f(v["freq"])
        # Dialog prompts explicitly identify Rm and M as mutual resistance
        # and mutual inductance. For a balanced positive-sequence line,
        # Z1 = (R-Rm) + j*2*pi*f*(L-M).
        assert "Mutual resistance" in next(q["prompt"] for q in x["dialog_parameters"] if q["name"]=="Rm")
        assert "Mutual inductance" in next(q["prompt"] for q in x["dialog_parameters"] if q["name"]=="M")
        r_ohm=(f(v["R"])-f(v["Rm"]))*length
        x_ohm=2*math.pi*freq*(f(v["L"])-f(v["M"]))*1e-3*length
        r_pu=r_ohm/zbase; x_pu=x_ohm/zbase
        r_ref=f(b["source_r_pu"]); x_ref=f(b["source_x_pu"])
        lines.append({
            "component":name,"from_bus":component_ends(name,"line")[0],"to_bus":component_ends(name,"line")[1],
            "length_km":length,"frequency_hz":freq,
            "R_ohm_per_km":f(v["R"]),"Rm_mutual_ohm_per_km":f(v["Rm"]),
            "L_mH_per_km":f(v["L"]),"M_mutual_mH_per_km":f(v["M"]),
            "positive_sequence_R_pu":r_pu,"matpower_R_pu":r_ref,"R_relative_error":relerr(r_pu,r_ref),
            "positive_sequence_X_pu":x_pu,"matpower_X_pu":x_ref,"X_relative_error":relerr(x_pu,x_ref),
            "rateA_MVA_reference_only":b["rateA_MVA"]
        })

    transformers=[]
    for x in inv["transformer_components"]:
        v=x["parameter_values"]; name=x["name"]
        b=mapped[("transformer",name)]
        r_pu=f(v["pu_Rw1"])+f(v["pu_Rw2"])
        x_pu=f(v["pu_Xl1"])+f(v["pu_Xl2"])
        r_ref=f(b["source_r_pu"]); x_ref=f(b["source_x_pu"])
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
            "rateA_MVA_reference_only":b["rateA_MVA"],
            "winding_rating_equivalence_verified":False,
            "tap_equivalence_verified":False
        })

    max_r=max(x["R_relative_error"] for x in lines)
    max_x=max(x["X_relative_error"] for x in lines)
    max_tf_r=max(x["R_absolute_error_pu"] for x in transformers)
    max_tf_x=max(x["X_absolute_error_pu"] for x in transformers)
    line_r_ok=sum(x["R_relative_error"]<=1e-4 for x in lines)
    line_x_ok=sum(x["X_relative_error"]<=1e-2 for x in lines)
    tf_x_ok=sum(x["X_absolute_error_pu"]<=1e-10 for x in transformers)
    tf_r_exact=sum(x["R_absolute_error_pu"]<=1e-10 for x in transformers)
    tf_r_zero_ref=sum(x["matpower_R_pu"]==0 for x in transformers)
    tf_tap_missing=sum(not x["native_explicit_tap_parameter_names"] for x in transformers)
    tf_nonunity_tap=sum(abs(x["matpower_tap_ratio"]-1)>1e-12 for x in transformers)
    tf_22kv_windings=sum(1 for x in transformers for k in ("native_VRated1_kV","native_VRated2_kV") if abs(x[k]-22)<1e-9)
    tf_345kv_windings=sum(1 for x in transformers for k in ("native_VRated1_kV","native_VRated2_kV") if abs(x[k]-345)<1e-9)
    srated_units=sorted(set(x["native_SRated_unit"] for x in transformers))
    srated_values=sorted(set(x["native_SRated"] for x in transformers))

    assert line_r_ok==34,(line_r_ok,max_r)
    assert line_x_ok==34,(line_x_ok,max_x)
    assert tf_x_ok==12,(tf_x_ok,max_tf_x)
    assert tf_r_exact==8,(tf_r_exact,max_tf_r)
    assert tf_r_zero_ref==4
    assert tf_tap_missing==12
    assert tf_nonunity_tap==11
    assert tf_22kv_windings==6 and tf_345kv_windings==18
    assert srated_values==[100.0] and srated_units==["MW"]

    report={
      "status":"PASS_PARAMETER_COMPARISON_WITH_EXPLICIT_TRANSFORMER_LIMITATIONS",
      "reference":{
        "source":mp["source"],"baseMVA":base_mva,"transmission_line_base_kV":base_kv,
        "Zbase_ohm":zbase,"frequency_hz":60.0
      },
      "line_results":{
        "matched_components":len(lines),
        "positive_sequence_resistance_formula":"(R - Rm) * length / Zbase",
        "positive_sequence_reactance_formula":"2*pi*f*(L - M)*1e-3*length / Zbase",
        "resistance_matches_with_relative_error_le_1e-4":line_r_ok,
        "reactance_matches_with_relative_error_le_1pct":line_x_ok,
        "max_relative_R_error":max_r,"max_relative_X_error":max_x,
        "component_details":lines,
        "series_R_X_equivalence_verified":True,
        "charging_susceptance_equivalence_verified":False,
        "continuous_ampacity_verified":False
      },
      "transformer_results":{
        "matched_components":len(transformers),
        "native_series_resistance_formula":"pu_Rw1 + pu_Rw2",
        "native_series_reactance_formula":"pu_Xl1 + pu_Xl2",
        "series_X_exact_numeric_matches":tf_x_ok,
        "series_R_exact_numeric_matches":tf_r_exact,
        "matpower_zero_R_branches_with_native_nonzero_winding_R":tf_r_zero_ref,
        "max_absolute_R_difference_pu":max_tf_r,
        "max_absolute_X_difference_pu":max_tf_x,
        "native_SRated_values":srated_values,
        "native_SRated_units":srated_units,
        "matpower_RATE_A_MVA_range":[min(x["rateA_MVA_reference_only"] for x in transformers),max(x["rateA_MVA_reference_only"] for x in transformers)],
        "native_winding_voltage_rating_counts_kV":{"22":tf_22kv_windings,"345":tf_345kv_windings},
        "matpower_bus_base_voltage_kV":mp["all_reference_bus_base_kV"],
        "native_explicit_tap_parameter_count":12-tf_tap_missing,
        "matpower_nonunity_tap_count":tf_nonunity_tap,
        "component_details":transformers,
        "series_R_X_numeric_equivalence_verified":False,
        "winding_voltage_base_equivalence_verified":False,
        "tap_equivalence_verified":False,
        "continuous_thermal_rating_equivalence_verified":False
      },
      "thermal_limit_boundary":{
        "line_blocks_expose_ampacity_or_thermal_rating_parameter":False,
        "matpower_RATE_A_is_native_simscape_thermal_limit":False,
        "matpower_rateA_current_conversion_valid_on_all_native_transformer_windings":False,
        "full_network_safety_certified":False
      },
      "interpretation":(
        "The 34 native line blocks match MATPOWER case39 positive-sequence series R/X when the documented "
        "mutual terms are included: R1=R-Rm and X1=2*pi*f*(L-M). This resolves the apparent 4x resistance "
        "difference that would result from incorrectly ignoring Rm. All 34 R matches are within 1e-4 relative "
        "error and all 34 X matches are within 1%. For transformers, all 12 series leakage reactances match "
        "numerically and 8/12 series resistances match exactly; four MATPOWER zero-R branches have native "
        "winding resistance sum 1e-4 pu. However, native SRated is 100 MW for every transformer, while "
        "MATPOWER RATE_A is 500-1800 MVA; 11 reference tap ratios are non-unity but the native transformer "
        "dialog has no explicit tap parameter; and six native windings are rated 22 kV whereas all MATPOWER "
        "case39 bus baseKV entries are 345 kV. Therefore transformer rating, tap, and winding-side current "
        "equivalence are not established. RATE_A remains a reference benchmark value, not a certified native "
        "thermal limit. Full-grid and intersample safety remain uncertified."
      )
    }
    OUT.parent.mkdir(parents=True,exist_ok=True)
    OUT.write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({
      "status":report["status"],
      "line_R_matches":f"{line_r_ok}/34","line_X_matches":f"{line_x_ok}/34",
      "line_max_relative_errors":{"R":max_r,"X":max_x},
      "transformer_X_matches":f"{tf_x_ok}/12","transformer_R_exact_matches":f"{tf_r_exact}/12",
      "transformer_R_zero_ref_nonzero_native":tf_r_zero_ref,
      "nonunity_reference_taps_without_native_tap_parameters":f"{tf_nonunity_tap}/12",
      "native_22kV_winding_count":tf_22kv_windings,
      "full_network_safety_certified":False
    },indent=2))

if __name__=="__main__":
    main()
