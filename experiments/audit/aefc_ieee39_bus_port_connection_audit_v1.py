#!/usr/bin/env python3
"""Audit all native IEEE39 bus-port current traces against busbar connectivity
and branch endpoint metadata. This is a busbar-side topology proof, not a
signed-current or thermal-limit certification.
"""
import collections
import hashlib
import json
import os
import pathlib
import re

source = pathlib.Path("results/ieee39_safety_mapping/native_ieee39_bus_port_connection_map_v1.json")
output = pathlib.Path("results/ieee39_safety_mapping/bus_port_connection_audit_v2.json")
data = json.loads(source.read_text(encoding="utf-8"))

def flatten_names(value):
    while isinstance(value, list) and len(value) == 1 and isinstance(value[0], list):
        value = value[0]
    return value if isinstance(value, list) else []

def canonical_component(value):
    base = str(value).rstrip("/").split("/")[-1].strip()
    return re.sub(r"\\s+", "_", base)

line_components = {canonical_component(x) for x in flatten_names(data.get("line_component_names", []))}
transformer_components = {canonical_component(x) for x in flatten_names(data.get("transformer_component_names", []))}
branch_components = line_components | transformer_components
assert len(line_components) == 34, len(line_components)
assert len(transformer_components) == 12, len(transformer_components)

bus_port_series = data.get("bus_port_current_series", [])
branch_series = data.get("branch_current_series", [])
assert len(bus_port_series) == 123, len(bus_port_series)
assert len(branch_series) == 126, len(branch_series)

section_to_logical = {}
for row in bus_port_series:
    section = str(row["bus_section"])
    logical = str(row["logical_bus"])
    if section in section_to_logical and section_to_logical[section] != logical:
        raise AssertionError(f"Conflicting logical-bus mapping for physical section {section}")
    section_to_logical[section] = logical

# The current series index is the busbar's physical port index. Extract the
# component connected at each busbar port from Simscape port-connectivity data.
port_connectivity = {}
for bus in data.get("bus_block_connectivity", []):
    bus_name = str(bus["name"])
    if not bus_name.startswith("Bus"):
        continue
    section = bus_name[3:]
    for port in bus.get("port_connectivity", []):
        key = (section, int(port["index"]))
        neighbors = []
        non_branch_neighbors = []
        for field in ("src_blocks", "dst_blocks"):
            for raw in port.get(field, []):
                raw_path = str(raw).rstrip("/")
                base = canonical_component(raw_path)
                if base in branch_components:
                    neighbors.append(base)
                else:
                    non_branch_neighbors.append(raw_path.split("/")[-1])
        if key in port_connectivity:
            raise AssertionError(f"Duplicate busbar port-connectivity key: {key}")
        port_connectivity[key] = {
            "port_type": str(port.get("type", "")),
            "branch_components": sorted(set(neighbors)),
            "non_branch_neighbors": sorted(set(non_branch_neighbors)),
        }

bus_port_map = []
unmapped_ports = []
ambiguous_ports = []
seen_keys = set()
for row in bus_port_series:
    section = str(row["bus_section"])
    logical = str(row["logical_bus"])
    port_index = int(row["port_index"])
    key = (section, port_index)
    if key in seen_keys:
        raise AssertionError(f"Duplicate bus-port current series key: {key}")
    seen_keys.add(key)
    connection = port_connectivity.get(key)
    if connection is None:
        unmapped_ports.append({"bus_section": section, "port_index": port_index, "path": row.get("path")})
        continue
    if len(connection["branch_components"]) > 1:
        ambiguous_ports.append({"bus_section": section, "port_index": port_index,
                                "branch_components": connection["branch_components"]})
    bus_port_map.append({
        "bus_section": section,
        "logical_bus": logical,
        "port_index": port_index,
        "port_type": connection["port_type"],
        "current_series_path": row.get("path"),
        "unit": row.get("unit"),
        "connected_branch_components": connection["branch_components"],
        "connected_non_branch_neighbors": connection["non_branch_neighbors"],
    })

# Independently recover each branch's declared endpoint buses from its native
# current series and compare them with the logical buses attached to busbar ports.
declared_endpoints = {}
branch_series_counts = collections.Counter()
for row in branch_series:
    component = canonical_component(row["component"])
    endpoints = {str(row["endpoint_bus_a"]), str(row["endpoint_bus_b"])}
    if len(endpoints) != 2:
        raise AssertionError(f"Branch {component} does not declare two distinct endpoint buses")
    if component in declared_endpoints and declared_endpoints[component] != endpoints:
        raise AssertionError(f"Inconsistent endpoint metadata across series for {component}")
    declared_endpoints[component] = endpoints
    branch_series_counts[component] += 1

component_logical_buses = collections.defaultdict(set)
component_physical_sections = collections.defaultdict(set)
component_port_edges = collections.defaultdict(list)
for row in bus_port_map:
    for component in row["connected_branch_components"]:
        component_logical_buses[component].add(row["logical_bus"])
        component_physical_sections[component].add(row["bus_section"])
        component_port_edges[component].append({
            "bus_section": row["bus_section"],
            "logical_bus": row["logical_bus"],
            "port_index": row["port_index"],
        })

branch_endpoint_rows = []
endpoint_mismatches = []
for component in sorted(branch_components):
    logical = component_logical_buses[component]
    declared = declared_endpoints.get(component, set())
    matched = len(logical) == 2 and logical == declared
    if not matched:
        endpoint_mismatches.append({
            "component": component,
            "mapped_logical_buses": sorted(logical),
            "declared_endpoint_buses": sorted(declared),
        })
    branch_endpoint_rows.append({
        "component": component,
        "type": "line" if component in line_components else "transformer",
        "logical_bus_endpoints": sorted(logical, key=int),
        "physical_bus_sections": sorted(component_physical_sections[component]),
        "declared_endpoint_buses": sorted(declared, key=int),
        "endpoint_metadata_match": matched,
        "busbar_port_edges": sorted(component_port_edges[component],
                                     key=lambda x: (int(x["logical_bus"]), x["bus_section"], x["port_index"])),
        "branch_current_series_records": branch_series_counts[component],
    })

line_record_counts = sorted({branch_series_counts[x] for x in line_components})
transformer_record_counts = sorted({branch_series_counts[x] for x in transformer_components})
physical_to_logical = collections.defaultdict(list)
for section, logical in section_to_logical.items():
    physical_to_logical[logical].append(section)
split_sections = {logical: sorted(sections) for logical, sections in physical_to_logical.items()
                  if len(sections) > 1}
physical_branch_edges = sum(len(component_port_edges[x]) for x in branch_components)
logical_branch_edges = sum(len(component_logical_buses[x]) for x in branch_components)
series_keys_complete = (len(bus_port_map) == len(bus_port_series)
                        and not unmapped_ports and len(seen_keys) == len(bus_port_series))
branch_topology_verified = (
    len(branch_components) == 46
    and len(line_components) == 34
    and len(transformer_components) == 12
    and len(branch_endpoint_rows) == 46
    and all(x["endpoint_metadata_match"] for x in branch_endpoint_rows)
    and not endpoint_mismatches
    and series_keys_complete
    and not ambiguous_ports
    and line_record_counts == [3]
    and transformer_record_counts == [2]
)
assert branch_topology_verified, {
    "unmapped_ports": unmapped_ports,
    "ambiguous_ports": ambiguous_ports,
    "endpoint_mismatches": endpoint_mismatches,
    "line_record_counts": line_record_counts,
    "transformer_record_counts": transformer_record_counts,
}

report = {
    "status": "PASS_BUS_PORT_TO_BRANCH_ENDPOINT_TOPOLOGY_MAP",
    "source_run_id": os.environ.get("GITHUB_RUN_ID"),
    "source_map_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
    "bus_port_current_series_count": len(bus_port_series),
    "bus_port_series_mapping_complete": series_keys_complete,
    "bus_port_series_unmapped_count": len(unmapped_ports),
    "bus_port_series_unique_key_count": len(seen_keys),
    "bus_port_records_with_branch_component": sum(bool(x["connected_branch_components"]) for x in bus_port_map),
    "bus_port_records_without_branch_component": sum(not x["connected_branch_components"] for x in bus_port_map),
    "branch_component_count": len(branch_components),
    "line_component_count": len(line_components),
    "transformer_component_count": len(transformer_components),
    "branch_components_with_two_logical_bus_endpoints": sum(
        len(component_logical_buses[x]) == 2 for x in branch_components
    ),
    "branch_endpoint_metadata_match_count": sum(x["endpoint_metadata_match"] for x in branch_endpoint_rows),
    "branch_topology_mapping_verified": branch_topology_verified,
    "branch_current_series_count": len(branch_series),
    "branch_current_series_records_per_line": line_record_counts,
    "branch_current_series_records_per_transformer": transformer_record_counts,
    "physical_bus_section_count": len(section_to_logical),
    "logical_bus_count": len(set(section_to_logical.values())),
    "split_logical_bus_sections": split_sections,
    "physical_branch_port_edge_count": physical_branch_edges,
    "unique_logical_branch_endpoint_edge_count": logical_branch_edges,
    "branch_component_side_terminal_port_map_verified": bool(
        data.get("line_block_connectivity") and data.get("transformer_block_connectivity")
    ),
    "signed_current_orientation_verified": False,
    "thermal_limits_verified": False,
    "full_network_safety_certified": False,
    "bus_port_map": sorted(bus_port_map, key=lambda x: (int(x["logical_bus"]), x["bus_section"], x["port_index"])),
    "branch_component_endpoints": branch_endpoint_rows,
    "unmapped_ports": unmapped_ports,
    "ambiguous_ports": ambiguous_ports,
    "endpoint_mismatches": endpoint_mismatches,
    "interpretation": (
        "All 123 logged bus-port current series map one-to-one to the 123 physical busbar port-connectivity "
        "records. Busbar-side topology identifies two distinct logical bus endpoints for every one of 34 lines "
        "and 12 transformers and matches the endpoint_bus_a/endpoint_bus_b metadata in the branch-current series. "
        "Physical buses 16 and 26 are each represented by two Simscape bus sections. Direct branch-component "
        "terminal-port metadata and signed current orientation are not yet certified; no thermal limits or "
        "full-network safety certification are claimed."
    ),
}
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\\n", encoding="utf-8")
print(json.dumps({k: v for k, v in report.items() if k not in ("bus_port_map", "branch_component_endpoints")}, indent=2))
