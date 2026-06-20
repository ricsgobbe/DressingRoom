import SwiftUI

/// The 13 fine-grained clothing categories defined by the DeepFashion2 dataset.
///
/// Label indices match the dataset's original annotation scheme (0-indexed).
/// https://github.com/switchablenorms/DeepFashion2
enum DeepFashion2Category: Int, CaseIterable {
    case shortSleevTop      = 0
    case longSleevTop       = 1
    case shortSleevOutwear  = 2
    case longSleevOutwear   = 3
    case vest               = 4
    case sling              = 5
    case shorts             = 6
    case trousers           = 7
    case skirt              = 8
    case shortSleevDress    = 9
    case longSleevDress     = 10
    case vestDress          = 11
    case slingDress         = 12

    // MARK: - Display

    // nonisolated: these are pure value computations. Without the keyword, the
    // project-wide SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor would make them
    // @MainActor, which would prevent access from actor-isolated async methods.
    nonisolated var displayName: String {
        switch self {
        case .shortSleevTop:     return "Short Sleeve Top"
        case .longSleevTop:      return "Long Sleeve Top"
        case .shortSleevOutwear: return "Short Sleeve Outwear"
        case .longSleevOutwear:  return "Long Sleeve Outwear"
        case .vest:              return "Vest"
        case .sling:             return "Sling"
        case .shorts:            return "Shorts"
        case .trousers:          return "Trousers"
        case .skirt:             return "Skirt"
        case .shortSleevDress:   return "Short Sleeve Dress"
        case .longSleevDress:    return "Long Sleeve Dress"
        case .vestDress:         return "Vest Dress"
        case .slingDress:        return "Sling Dress"
        }
    }

    nonisolated var systemImage: String {
        switch bodyRegion {
        case .upper: return "tshirt"
        case .lower: return "figure.stand"
        case .full:  return "person.crop.rectangle"
        }
    }

    nonisolated var accentColor: Color {
        switch bodyRegion {
        case .upper: return .blue
        case .lower: return .indigo
        case .full:  return .purple
        }
    }

    // MARK: - Body region

    enum BodyRegion { case upper, lower, full }

    nonisolated var bodyRegion: BodyRegion {
        switch self {
        case .shortSleevTop, .longSleevTop,
             .shortSleevOutwear, .longSleevOutwear,
             .vest, .sling:
            return .upper
        case .shorts, .trousers, .skirt:
            return .lower
        case .shortSleevDress, .longSleevDress,
             .vestDress, .slingDress:
            return .full
        }
    }
}
