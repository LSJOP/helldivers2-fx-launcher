import Foundation
import Network

enum STUNBinding {
    static let primary = (host: "stun.cloudflare.com", port: UInt16(3478))
    static let backup = (host: "stun.l.google.com", port: UInt16(19302))

    static func requestBytes(transaction: [UInt8]) -> [UInt8] { [0, 1, 0, 0, 0x21, 0x12, 0xa4, 0x42] + transaction }
    static func matchesSuccess(_ data: Data, transaction: [UInt8]) -> Bool {
        matches(data, transaction: transaction, type: 1)
    }

    static func matchesError(_ data: Data, transaction: [UInt8]) -> Bool {
        matches(data, transaction: transaction, type: 0x11)
    }

    private static func matches(_ data: Data, transaction: [UInt8], type: UInt8) -> Bool {
        let b = Array(data)
        guard transaction.count == 12, b.count >= 20, b[0] == 1, b[1] == type,
              Array(b[4..<8]) == [0x21, 0x12, 0xa4, 0x42], Array(b[8..<20]) == transaction else { return false }
        let length = Int(b[2]) * 256 + Int(b[3])
        return length % 4 == 0 && length + 20 == b.count
    }
    static func publicMapping(_ data: Data, transaction: [UInt8]) -> Bool {
        mappedPublicAddress(data, transaction: transaction)?.family == 4
    }

    struct Mapping: Equatable {
        let text: String
        let family: Int
    }

    static func mappedPublicAddress(_ data: Data, transaction: [UInt8]) -> Mapping? {
        guard matchesSuccess(data, transaction: transaction) else { return nil }
        let bytes = Array(data)
        var offset = 20
        var mapped: Mapping?
        var xorMapped: Mapping?
        while offset + 4 <= bytes.count {
            let kind = Int(bytes[offset]) * 256 + Int(bytes[offset + 1])
            let length = Int(bytes[offset + 2]) * 256 + Int(bytes[offset + 3])
            guard offset + 4 + length <= bytes.count else { return nil }
            if kind == 0x20 || kind == 1 {
                guard length == 8 || length == 20, bytes[offset + 4] == 0 else { return nil }
                let family = bytes[offset + 5]
                guard (family == 1 && length == 8) || (family == 2 && length == 20) else { return nil }
                var port = Int(bytes[offset + 6]) * 256 + Int(bytes[offset + 7])
                var address = Array(bytes[(offset + 8)..<(offset + 4 + length)])
                if kind == 0x20 {
                    port ^= 0x2112
                    for index in address.indices { address[index] ^= bytes[4 + index] }
                }
                guard port > 0 else { return nil }
                let mapping: Mapping
                if family == 1, let ip = IPv4Address(Data(address)), PublicNetworkAddress.isIPv4(ip) {
                    mapping = .init(text: ip.debugDescription, family: 4)
                } else if family == 2, let ip = IPv6Address(Data(address)), PublicNetworkAddress.isIPv6(ip) {
                    mapping = .init(text: ip.debugDescription, family: 6)
                } else {
                    return nil
                }
                if kind == 0x20 {
                    guard xorMapped == nil else { return nil }
                    xorMapped = mapping
                } else {
                    guard mapped == nil else { return nil }
                    mapped = mapping
                }
            }
            offset += 4 + ((length + 3) / 4) * 4
        }
        guard offset == bytes.count, let address = xorMapped ?? mapped else { return nil }
        if let xorMapped, let mapped, xorMapped != mapped { return nil }
        return address
    }

    /// Capability hints only. RFC 5780 probes require a trusted alternate address and one UDP socket.
    static func hasBehaviorAttributes(_ data: Data) -> Bool {
        let bytes = Array(data)
        var offset = 20
        var attributes: Set<UInt16> = []
        while offset + 4 <= bytes.count {
            let kind = UInt16(bytes[offset]) * 256 + UInt16(bytes[offset + 1])
            let size = Int(bytes[offset + 2]) * 256 + Int(bytes[offset + 3])
            guard offset + 4 + size <= bytes.count else { return false }
            if size == 8, bytes[offset + 5] == 1, kind == 0x802b || kind == 0x802c {
                attributes.insert(kind)
            }
            offset += 4 + ((size + 3) / 4) * 4
        }
        return offset == bytes.count && attributes.count == 2
    }
}


enum PublicNetworkAddress {
    static func isIPv4(_ address: IPv4Address) -> Bool {
        let octets = Array(address.rawValue)
        let a = octets[0], b = octets[1], c = octets[2]
        switch (a, b, c) {
        case (0, _, _), (10, _, _), (127, _, _), (224...255, _, _),
             (100, 64...127, _), (169, 254, _), (172, 16...31, _), (192, 168, _),
             (192, 0, 0), (192, 0, 2), (192, 88, 99), (198, 18...19, _), (198, 51, 100), (203, 0, 113):
            return false
        default:
            return true
        }
    }

    static func isIPv6(_ address: IPv6Address) -> Bool {
        let bytes = Array(address.rawValue)
        return bytes[0] & 0xe0 == 0x20 &&
            Array(bytes.prefix(4)) != [0x20, 0x01, 0x0d, 0xb8] &&
            !(bytes[0] == 0x3f && bytes[1] & 0xf0 == 0xf0)
    }
}
