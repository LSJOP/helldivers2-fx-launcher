import Foundation

/// A projection of the already sorted, filtered display list. No inventory or
/// provider order is mutated, including when rows disappear on the last page.
struct ModPage: Equatable, Sendable {
    static let sizes = [12, 24, 48]
    static func validSize(_ value: Int) -> Int { sizes.contains(value) ? value : 12 }

    let count: Int
    let size: Int
    let number: Int
    let total: Int

    init(count: Int, size: Int, requested: Int) {
        self.count = max(0, count)
        self.size = Self.validSize(size)
        total = count > 0 ? 1 + (count - 1) / self.size : 1
        number = min(total, max(requested, 1))
    }

    var numbers: [Int] {
        if total <= 7 { return Array(1...total) }
        let start = min(max(number - 2, 2), total - 5)
        return [1] + Array(start...(start + 4)) + [total]
    }

    func slice<T>(_ items: [T]) -> [T] {
        Array(items.dropFirst((number - 1) * size).prefix(size))
    }
}
