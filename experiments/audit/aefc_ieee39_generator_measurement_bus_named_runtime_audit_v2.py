#!/usr/bin/env python3
import json,pathlib
p=pathlib.Path("results/ieee39_safety_mapping/native_ieee39_generator_measurement_bus_named_runtime_probe_v2.json")
o=pathlib.Path("results/ieee39_safety_mapping/generator_measurement_bus_named_runtime_audit_v2.json")
d=json.loads(p.read_text(encoding="utf-8"))
records=d["per_generator_bus_captures"]
assert len(records)==10
assert d["full_generator_bus_dimension"]==30
assert d["runtime_samples"]==7
assert all(x["dataset_element_count"]==3 for x in records),[(x["generator"],x["dataset_element_count"]) for x in records]
assert all(len(x["elements"])==3 for x in records)
names=[[e["name"] for e in x["elements"]] for x in records]
assert len({tuple(x) for x in names})==1,names
report={
 "status":"PASS_NAMED_GENERATOR_BUS_RUNTIME_CAPTURE",
 "generator_count":10,
 "per_generator_bus_element_count":3,
 "per_generator_bus_element_names":names[0],
 "per_generator_bus_element_units":[e["unit"] for e in records[0]["elements"]],
 "runtime_dimension":d["full_generator_bus_dimension"],
 "runtime_samples":d["runtime_samples"],
 "flattened_vector_order_verified":d["flattened_vector_order_verified"],
 "flattened_vector_order_max_abs_error":d["flattened_vector_order_max_abs_error"],
 "flattened_vector_order_max_relative_error":d["flattened_vector_order_max_relative_error"],
 "rotor_angle_bus_element_identifier":names[0][2],
 "measurements_sink_fields":d["measurements_sink_fields"],
 "measurements_sink_selects_rotor_angle":False,
 "generator_bus_routed_to_AEFCNativeController":False,
 "controller_physical_measurement_channels":4,
 "sensor_integrity_verified":False,
 "sensor_error_bounds_verified":False,
 "full_network_safety_certified":False,
 "interpretation":"This resolves named runtime fields for the existing generator bus. It does not make the model-generated measurements trusted sensors or certify full-grid state coverage."
}
o.parent.mkdir(parents=True,exist_ok=True)
o.write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
print(json.dumps(report,indent=2))
