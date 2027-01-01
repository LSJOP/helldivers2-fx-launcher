import Foundation

extension ModManager {
    struct Suggestions {
        var equipment, author, similar, popular, ready: [ModOffer]
    }

    /// Work from the same cached result set. A provider's likes rank
    /// breaks ties within that channel only, never changes compatibility.
    func related(to item: ModOffer) -> Suggestions {
        let targets = item.listing?.replacements ?? []
        var seen: Set<String> = [item.id]
        var scores = [String: Int]()
        let all = recommendations.offers.filter { candidate in
            guard candidate.id != item.id, !candidate.entry.component,
                  candidate.listing?.unavailable != true, candidate.listing?.discontinued != true,
                  candidate.entry.source != item.entry.source || candidate.entry.bundled else { return false }
            let status = compatibility(of: candidate)
            guard status != .incompatible else { return false }
            scores[candidate.id] = (status == .tested ? 8 : status == .targeted ? 4 : 0)
                + (candidate.listing?.thumbnail == nil ? 0 : 2) + (candidate.updatedAt == nil ? 0 : 1)
            return true
        }.sorted { a, b in
            if scores[a.id] != scores[b.id] { return (scores[a.id] ?? 0) > (scores[b.id] ?? 0) }
            return (a.updatedAt ?? .distantPast) > (b.updatedAt ?? .distantPast)
        }
        func take(_ rows: [ModOffer], limit: Int = 2) -> [ModOffer] {
            var result = [ModOffer]()
            for value in rows where seen.insert(value.id).inserted {
                result.append(value)
                if result.count == limit { break }
            }
            return result
        }
        let gear = take(all.filter { other in
            other.listing?.replacements.contains { replacement in
                targets.contains { $0.sameEquipment(replacement) }
            } == true
        })
        let author = take(all.filter { other in
            if let profile = item.listing?.authorURL, let otherProfile = other.listing?.authorURL {
                return profile == otherProfile
            }
            return item.platform == other.platform && !item.entry.author.isEmpty && item.entry.author == other.entry.author
        })
        let similar = all.filter { item.categoryKey != "other" && $0.categoryKey == item.categoryKey }
        let popular = take(ModSort.popularity.sort(similar.filter { $0.rank != nil }), limit: 1)
        let peers = take(similar)
        let ready = take(all.filter { candidate in
            guard inventory?[candidate.entry.installID] == nil, !candidate.entry.requires.isEmpty, let catalog else { return false }
            let requirements = catalog.dependencies(of: [candidate.entry.id], declared: Array(candidate.entry.requires.keys))
            return requirements.allSatisfy { id in
                guard let spec = catalog[id], let dep = inventory?[id], dep.enabled, dep.filesOK == true,
                      !dep.changed, !dep.dependencyIssue, !dep.stale else { return false }
                return dep.version == spec.version && (candidate.entry.requires[id] ?? dep.version) == dep.version
            }
        }, limit: 1)
        return Suggestions(equipment: gear, author: author, similar: peers, popular: popular, ready: ready)
    }
}
