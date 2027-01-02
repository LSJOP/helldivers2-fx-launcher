#!/usr/bin/env python3
"""Compile DB-IP Lite IPv4 ranges, IPv6 country boundaries and Natural Earth representative points."""
import argparse
import csv
import gzip
import ipaddress
import json
from pathlib import Path
import struct


def build_ipv6(ranges_file, output):
    # One inclusive 128-bit start and ISO code per change. Explicit unknown
    # boundaries prevent the previous country leaking into unallocated gaps.
    data = bytearray()
    next_start = int(ipaddress.IPv6Address("2000::"))
    limit = int(ipaddress.IPv6Address("4000::"))
    last = None
    def boundary(address, country):
        nonlocal last
        if last != country:
            data.extend(address.to_bytes(16, "big") + country.encode("ascii"))
            last = country
    with gzip.open(ranges_file, "rt", encoding="utf-8") as source:
        for start, end, code in csv.reader(source):
            if ":" not in start:
                continue
            first = max(int(ipaddress.IPv6Address(start)), 1 << 125)
            stop = min(int(ipaddress.IPv6Address(end)) + 1, limit)
            if stop <= first:
                continue
            if first < next_start or len(code) != 2 or not code.isalpha():
                raise ValueError("Invalid DB-IP IPv6 row")
            if first > next_start:
                boundary(next_start, "ZZ")
            boundary(first, code)
            next_start = stop
    if not data:
        raise ValueError("No IPv6 ranges compiled")
    if next_start < limit:
        boundary(next_start, "ZZ")
    (output / "geoip-v6-country.bin").write_bytes(data)
    print(f"Compiled {len(data) // 18} IPv6 country boundaries")


def build(ranges_file, map_file, output):
    centers = {}
    for feature in json.loads(map_file.read_text())["features"]:
        props = feature["properties"]
        code = props["ISO_A2_EH"]
        if len(code) != 2 or not code.isalpha():
            continue
        geometry = feature["geometry"]
        polygons = geometry["coordinates"]
        if geometry["type"] == "Polygon":
            polygons = [polygons]
        # Use the largest exterior polygon so distant outlying islands do not move the point.
        def stats(points):
            area = x = y = 0
            for (x0, y0), (x1, y1) in zip(points, points[1:]):
                cross = x0 * y1 - x1 * y0
                area += cross
                x += (x0 + x1) * cross
                y += (y0 + y1) * cross
            return abs(area), [round(y / (3 * area), 3), round(x / (3 * area), 3)] if area else [0, 0]
        centers[code] = max((stats(polygon[0]) for polygon in polygons), key=lambda info: info[0])[1]

    build_ipv6(ranges_file, output)
    data = bytearray()
    previous = -1
    with gzip.open(ranges_file, "rt", encoding="utf-8") as source:
        for start, end, code in csv.reader(source):
            if ":" in start or code not in centers:
                continue
            first = int(ipaddress.IPv4Address(start))
            last = int(ipaddress.IPv4Address(end))
            if previous >= first or last < first:
                raise ValueError("DB-IP IPv4 ranges must be ordered and non-overlapping")
            data.extend(struct.pack(">II2s", first, last, code.encode("ascii")))
            previous = last
    if not data:
        raise ValueError("No IPv4 ranges compiled")
    (output / "geoip-v4-country.bin").write_bytes(data)
    (output / "geoip-country-centers.json").write_text(json.dumps(centers, sort_keys=True) + "\n")
    print(f"Compiled {len(data) // 10} IPv4 ranges, {len(centers)} representative points")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dbip", type=Path)
    parser.add_argument("natural_earth", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    build(args.dbip, args.natural_earth, args.output)
