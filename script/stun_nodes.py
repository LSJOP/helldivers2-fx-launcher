#!/usr/bin/env python3
"""Check the installed catalog and collect candidate evidence without scanning the public list."""
import argparse
import collections
import ipaddress
import json
import os
from pathlib import Path
import socket
import struct
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
APPROVALS = ROOT / "script/stun-node-approvals.json"
CATALOG = ROOT / "native-app/Resources/stun-nodes-v1.json"
CANDIDATES = CATALOG.with_name("stun-candidates-v1.json")
SEEDS = ROOT / "script/stun-node-candidates.json"
DERP_MAP = "https://controlplane.tailscale.com/derpmap/default"
DERP_COUNTRIES = dict(nyc="US", sea="US", sao="BR", ord="US", den="US", ams="NL", jnb="ZA",
                      mia="US", lax="US", par="FR", mad="ES", sfo="US", hkg="HK", tor="CA",
                      waw="PL", dbi="AE", nai="KE", nue="DE", iad="US", hel="FI", sin="SG",
                      fra="DE", syd="AU", bom="IN", tok="JP", lhr="GB", dfw="US")
HEADER = struct.Struct("!HHI12s")
COOKIE = 0x2112A442
MAX_SOURCE = 8 * 1024 * 1024


def fetch(url):
    with urllib.request.urlopen(url, timeout=6) as response:
        data = response.read(MAX_SOURCE + 1)
    if len(data) > MAX_SOURCE:
        raise ValueError("candidate source exceeded size limit")
    return data


def valid_response(data, nonce):
    if len(data) < HEADER.size:
        return False
    message, size, cookie, transaction = HEADER.unpack_from(data)
    if (message, cookie, transaction) != (0x101, COOKIE, nonce) or size % 4 or size + HEADER.size != len(data):
        return False
    offset = HEADER.size
    while offset + 4 <= len(data):
        attribute, length = struct.unpack_from("!HH", data, offset)
        offset += 4
        if offset + length > len(data):
            return False
        if attribute == 0x20 and length == 8 and data[offset:offset + 2] == b"\0\1":
            port, address = struct.unpack_from("!HI", data, offset + 2)
            if (port ^ (COOKIE >> 16)) and ipaddress.IPv4Address(address ^ COOKIE).is_global:
                return True
        offset += (length + 3) & ~3
    return False


def endpoint(node):
    return node["host"].rstrip(".").lower(), node["port"]


def check_catalog(approved, stable):
    by_id = {node["id"]: node for node in approved}
    if len(by_id) != len(approved) or len({node["id"] for node in stable}) != len(stable):
        raise ValueError("Duplicate STUN node ID")
    if len({endpoint(node) for node in stable}) != len(stable):
        raise ValueError("Duplicate enabled STUN endpoint")
    for node in stable:
        approval = by_id.get(node["id"])
        fields = ("id", "provider", "region", "country", "city", "latitude", "longitude", "host", "port",
                  "ipv4", "stun", "role", "source", "permission", "minimumIntervalSeconds")
        if (not approval or not node["available"] or
                any(node.get(field, 5 if field == "minimumIntervalSeconds" else None) != approval.get(field) for field in fields) or
                not node["ipv4"] or not node["stun"] or not 0 < node["port"] < 65536 or
                not isinstance(node.get("minimumIntervalSeconds", 5), int) or node.get("minimumIntervalSeconds", 5) < 5 or
                not node["permission"].startswith("https://") or
                not node.get("validation", "").startswith("https://github.com/") or
                (node["region"] and not node["country"])):
            raise ValueError(f"STUN node {node['id']} has no matching operational approval")


def check_candidates(candidates, approved, stable):
    if len({endpoint(node) for node in candidates}) != len(candidates) or len({node["id"] for node in candidates}) != len(candidates):
        raise ValueError("Duplicate candidate endpoint or ID")
    configured = {endpoint(node) for node in candidates}
    if not {endpoint(node) for node in approved + json.loads(SEEDS.read_text())} <= configured:
        raise ValueError("Explicit candidate missing")
    expected = {node["id"] for node in stable}
    enabled = {node["id"] for node in candidates if node["catalogStatus"] == "enabled"}
    if enabled != expected:
        raise ValueError("Candidate approval status differs from the runtime catalog")


def derp_candidates(data):
    if not data["Regions"]:
        raise ValueError("Empty DERP map")
    nodes = []
    for region in data["Regions"].values():
        code = region["RegionCode"]
        eligible = []
        for raw in region["Nodes"]:
            port = raw.get("STUNPort") or 3478
            if not 0 < port < 65536 or raw.get("RegionID") != region["RegionID"]:
                continue
            try:
                address = ipaddress.IPv4Address(raw["IPv4"])
            except (ValueError, KeyError):
                continue
            if address.is_global:
                eligible.append((raw, port))
        for index, (raw, port) in enumerate(sorted(eligible, key=lambda item: item[0]["Name"])):
            nodes.append(dict(id="tailscale-" + raw["Name"], provider="Tailscale", region="derp-" + code,
                              country=DERP_COUNTRIES.get(code), city=region["RegionName"],
                              latitude=region.get("Latitude"), longitude=region.get("Longitude"),
                              host=raw["HostName"], port=port, ipv4=True, stun=True,
                              ipv4Address=raw["IPv4"], regionID=region["RegionID"], regionCode=code,
                              regionName=region["RegionName"], stunOnly=raw.get("STUNOnly", False),
                              canPort80=raw.get("CanPort80", False), avoid=region.get("Avoid", False),
                              role="primary" if index == 0 else "backup", source=DERP_MAP,
                              permission=None, available=False, minimumIntervalSeconds=None))
    if not nodes:
        raise ValueError("No eligible DERP nodes")
    return nodes


def build_candidates(approved, stable, derp, observations):
    enabled = {node["id"] for node in stable}
    nodes = {}
    for node in approved + json.loads(SEEDS.read_text()) + derp:
        key = endpoint(node)
        if key in nodes:
            continue
        reason = "permission_unknown"
        if node["id"] in enabled:
            reason = "enabled"
        elif node.get("permission"):
            reason = "not_verified"
        elif node["provider"] == "Twilio":
            reason = "regional_alias_unverified"
        entry = dict(node, catalogStatus=reason)
        if observation := observations.get(node["id"]):
            entry["lastObservation"] = observation
            if observation != "binding_passed" and reason == "not_verified":
                entry["catalogStatus"] = "unavailable"
        nodes[key] = entry
    return sorted(nodes.values(), key=lambda node: (node["region"] or "", node["provider"], node["id"]))


def probe(node):
    nonce = os.urandom(12)
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as conn:
            conn.settimeout(3)
            conn.connect((node["host"], node["port"]))
            conn.send(HEADER.pack(1, 0, COOKIE, nonce))
            return "binding_passed" if valid_response(conn.recv(2048), nonce) else "invalid_binding_response"
    except OSError as error:
        return type(error).__name__


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--maintenance-output", type=Path)
    parser.add_argument("--derp-input", type=Path)
    parser.add_argument("--metadata-only", action="store_true")
    args = parser.parse_args()
    approved, stable = (json.loads(path.read_text()) for path in (APPROVALS, CATALOG))
    check_catalog(approved, stable)
    if CANDIDATES.exists():
        check_candidates(json.loads(CANDIDATES.read_text()), approved, stable)
    places = json.loads(CATALOG.with_name("stun-place-names.json").read_text())
    for node in stable + json.loads(CANDIDATES.read_text()):
        if node.get("city") and node["city"] not in places:
            raise ValueError(f"Missing Chinese place name for {node['city']}")
    print(f"Validated {len(stable)} formal STUN nodes")
    if args.maintenance_output:
        output = args.maintenance_output
        output.mkdir(parents=True, exist_ok=True)
        try:
            data = json.loads(args.derp_input.read_bytes() if args.derp_input else fetch(DERP_MAP))
            raw_count = sum(len(region["Nodes"]) for region in data["Regions"].values())
            derp = derp_candidates(data)
            source_available = True
        except (OSError, ValueError, KeyError, TypeError) as error:
            if not CANDIDATES.exists():
                raise
            derp = [node for node in json.loads(CANDIDATES.read_text()) if node["source"] == DERP_MAP]
            raw_count = None
            source_available = False
            print(f"Retained last DERP snapshot after {type(error).__name__}")
        # Existing positive evidence stays tied to its approved endpoint. A
        # pending approval can be verified without re-probing the Stable fleet.
        stable_ids = {node["id"] for node in stable}
        results = {} if args.metadata_only else {
            node["id"]: probe(node) for node in approved
            if node["id"] not in stable_ids and node.get("permission") and node.get("ipv4") and node.get("stun")
        }
        candidates = build_candidates(approved, stable, derp, results)
        check_candidates(candidates, approved, stable)
        for path, value in ((CATALOG, stable), (CANDIDATES, candidates)):
            (output / path.name).write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n")
        report = dict(sourceAvailable=source_available, rawDERPNodeCount=raw_count, eligibleDERPNodeCount=len(derp),
                      candidates=len(candidates), enabled=len(stable),
                      countryCoverage=sorted({n["country"] for n in stable if n["country"]}),
                      regionCoverage=collections.Counter(n["region"] or "global" for n in candidates),
                      enabledCoverage=collections.Counter(n["region"] or "global" for n in stable),
                      notEnabled={n["id"]: n["catalogStatus"] for n in candidates if n["catalogStatus"] != "enabled"},
                      priorityCoverage={country: {
                          "enabled": [node["id"] for node in stable if node["country"] == country],
                          "candidates": {node["id"]: node["catalogStatus"] for node in candidates
                                         if node["country"] == country and node["id"] not in stable_ids}
                      } for country in ("CN", "HK", "TW", "KR")},
                      newlyVerified=[node_id for node_id, outcome in results.items() if outcome == "binding_passed"],
                      minimumIntervals={node["id"]: node.get("minimumIntervalSeconds", 5) for node in stable},
                      reusedValidation={node["id"]: node["validation"] for node in stable},
                      probes=results)
        (output / "stun-maintenance.json").write_text(json.dumps(report, indent=2) + "\n")
        print(json.dumps({key: report[key] for key in ("rawDERPNodeCount", "candidates", "enabled", "probes")}))


if __name__ == "__main__":
    main()
