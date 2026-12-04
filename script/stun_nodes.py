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
HEADER = struct.Struct("!HHI12s")
COOKIE = 0x2112A442
PRIORITY_COUNTRIES = {"CN", "HK", "JP", "SG"}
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


def check_catalog(approved, stable):
    for field in ("id", "region", "country", "city", "latitude", "longitude", "host", "port", "ipv4", "stun",
                  "role", "source", "permission", "provider", "available"):
        if any(field not in item for item in approved + stable):
            raise ValueError(f"Missing STUN field {field}")
    approved_by_id = {node["id"]: node for node in approved}
    if len(approved_by_id) != len(approved) or len({node["id"] for node in stable}) != len(stable):
        raise ValueError("Duplicate STUN node")
    for node in stable:
        approval = approved_by_id.get(node["id"])
        if (approval is None or {key: value for key, value in node.items() if key not in {"validation", "available"}} !=
                {key: value for key, value in approval.items() if key != "available"} or not node["available"]):
            raise ValueError(f"STUN node {node['id']} has no matching approval")
        if not node["ipv4"] or not node["stun"] or not 0 < node["port"] < 65536:
            raise ValueError("Expected IPv4 UDP STUN Binding")
        if not isinstance(node.get("validation"), str) or not node["validation"].startswith("https://github.com/"):
            raise ValueError("Formal STUN nodes require reachable probe evidence")
        if node["region"] and (not node["country"] or node["latitude"] is None or node["longitude"] is None):
            raise ValueError("Fixed regions require verified geographic metadata")


def inspect_sources():
    always = "https://raw.githubusercontent.com/pradt2/always-online-stun/master/"
    reports = {}

    def check(label, action):
        try:
            reports[label] = action()
        except (OSError, ValueError, KeyError, TypeError) as error:
            reports[label] = {"available": False, "reason": type(error).__name__}

    def always_online():
        valid = fetch(always + "valid_ipv4s.txt").decode().splitlines()
        geoip = json.loads(fetch(always + "geoip_cache.txt"))
        ranges = (CATALOG.parent / "geoip-v4-country.bin").read_bytes()
        record_struct = struct.Struct(">II2s")

        def country(address):
            target = int(ipaddress.IPv4Address(address))
            low, high = 0, len(ranges) // record_struct.size
            while low < high:
                index = (low + high) // 2
                start, end, code = record_struct.unpack_from(ranges, index * record_struct.size)
                if target < start:
                    high = index
                elif target > end:
                    low = index + 1
                else:
                    return code.decode("ascii")
            return None

        counts = collections.Counter()
        geolocated = 0
        for line in valid:
            address = line.strip().rpartition(":")[0]
            location = geoip.get(address)
            if location and len(location) == 2 and all(isinstance(value, (int, float)) for value in location):
                geolocated += 1
            region = country(address)
            if region in PRIORITY_COUNTRIES:
                counts[region] += 1
        return {"ipv4_candidates": len(valid), "geolocated_candidates": geolocated, "region_counts": counts}

    def warpgate():
        data = json.loads(fetch("https://www.warpgate.io/servers.json"))
        return {"ipv4_udp_groups": len(data["STUN(see_ip)"]["IPv4"]["UDP"])}

    def tailscale():
        regions = json.loads(fetch("https://controlplane.tailscale.com/derpmap/default"))["Regions"].values()
        return [{"region": r["RegionCode"], "latitude": r["Latitude"], "longitude": r["Longitude"],
                 "nodes": [{"HostName": n["HostName"], "IPv4": n.get("IPv4"), "STUNPort": n.get("STUNPort", 3478)}
                           for n in r["Nodes"] if n.get("STUNPort", 3478) != -1]}
                for r in regions if r["RegionCode"] == "hkg"]

    check("always_online", always_online)
    check("warpgate", warpgate)
    check("tailscale_hong_kong", tailscale)
    return reports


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
    args = parser.parse_args()
    approved, stable = (json.loads(path.read_text()) for path in (APPROVALS, CATALOG))
    check_catalog(approved, stable)
    print(f"Validated {len(stable)} formal STUN nodes")
    if args.maintenance_output:
        output = args.maintenance_output
        output.mkdir(parents=True, exist_ok=True)
        # An unsuccessful observation never removes a formal entry or admits a candidate.
        sources = inspect_sources()
        results = {node["id"]: probe(node) for node in approved}
        (output / CATALOG.name).write_bytes(CATALOG.read_bytes())
        (output / "stun-maintenance.json").write_text(json.dumps({"sources": sources, "probes": results}, indent=2) + "\n")
        print(json.dumps(results))


if __name__ == "__main__":
    main()
