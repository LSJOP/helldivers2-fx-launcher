import Foundation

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
