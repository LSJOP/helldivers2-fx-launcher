import unittest

from stun_nodes import build_candidates, derp_candidates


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
