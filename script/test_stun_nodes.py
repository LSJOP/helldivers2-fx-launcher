import copy
import json
import unittest

from stun_nodes import APPROVALS, CANDIDATES, CATALOG, RUNTIME_ADMISSION, build_candidates, check_candidates, check_catalog, derp_candidates


class NodeCatalogChecks(unittest.TestCase):
    def test_eligible_derp_nodes_use_defaults_and_keep_source_metadata(self):
        region = {"RegionID": 19, "RegionCode": "hkg", "RegionName": "Hong Kong", "Nodes": [
            {"Name": "valid", "RegionID": 19, "HostName": "valid.example.org", "IPv4": "8.8.8.8"},
            {"Name": "disabled", "RegionID": 19, "HostName": "disabled.example.org", "IPv4": "8.8.4.4", "STUNPort": -1},
            {"Name": "no-ipv4", "RegionID": 19, "HostName": "v6.example.org", "IPv4": "none"},
            {"Name": "private", "RegionID": 19, "HostName": "local.example.org", "IPv4": "192.168.0.2"},
        ]}
        nodes = derp_candidates({"Regions": {"19": region}})
        self.assertEqual([(n["id"], n["port"], n["country"]) for n in nodes], [("tailscale-valid", 3478, "HK")])
        self.assertIsNone(nodes[0]["permission"])
        self.assertIsNone(nodes[0]["latitude"])

    def test_endpoint_normalisation_and_transient_status_do_not_enable_nodes(self):
        first = {"id": "verified-provider", "host": "test.example.org", "port": 3478, "region": None,
                 "permission": "https://example.org/policy", "provider": "Fixture"}
        duplicate = dict(first, id="duplicate", host="Test.EXAMPLE.ORG.")
        status = build_candidates([first], [], [duplicate], {"verified-provider": "timeout"})
        relevant = [item for item in status if item["id"] in {"verified-provider", "duplicate"}]
        self.assertEqual([item["catalogStatus"] for item in relevant], ["unavailable"])
        status = build_candidates([first], [first], [duplicate], {"verified-provider": "timeout"})
        verified = next(item for item in status if item["id"] == "verified-provider")
        self.assertEqual((verified["catalogStatus"], verified["lastObservation"]), ("enabled", "timeout"))


    def test_bundled_catalog_preserves_verified_and_runtime_admissions(self):
        approved, stable, candidates = (json.loads(path.read_text()) for path in (APPROVALS, CATALOG, CANDIDATES))
        check_catalog(approved, stable)
        check_candidates(candidates, approved, stable)
        runtime = [n for n in stable if n.get("admission") == "runtime"]
        self.assertEqual(len(stable) - len(runtime), 11)
        self.assertEqual({n["id"] for n in runtime}, set(RUNTIME_ADMISSION))
        self.assertTrue(all(n["permission"] is None and n["permissionStatus"] == "unconfirmed" for n in runtime))
        regenerated = build_candidates(approved, stable, candidates, {})
        check_candidates(regenerated, approved, stable)

    def test_runtime_admission_is_exact_and_does_not_create_evidence(self):
        approved, stable = (json.loads(path.read_text()) for path in (APPROVALS, CATALOG))
        for field, value in [("host", "modified.example.org"), ("permission", "https://example.org/terms"),
                             ("permissionStatus", "confirmed"), ("available", True),
                             ("validation", "https://github.com/example/example"), ("ipv4Address", "8.8.8.8")]:
            with self.subTest(field=field):
                altered_approved, altered_stable = copy.deepcopy(approved), copy.deepcopy(stable)
                for records in (altered_approved, altered_stable):
                    next(n for n in records if n["id"] == "douyu")[field] = value
                with self.assertRaises(ValueError):
                    check_catalog(altered_approved, altered_stable)

    def test_historical_node_still_requires_separate_operational_evidence(self):
        approved, stable = (json.loads(path.read_text()) for path in (APPROVALS, CATALOG))
        node = next(n for n in stable if n["id"] == "twilio-global")
        node.pop("validation")
        with self.assertRaisesRegex(ValueError, "operational approval"):
            check_catalog(approved, stable)
