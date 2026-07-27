import Foundation

package enum StatusVolumeIconLevel: Int, Equatable {
    case unavailable
    case muted
    case oneWave
    case twoWaves
    case threeWaves
    case fourWaves
    case fiveWaves

    package init(volume: Float?, isMuted: Bool?) {
        guard let volume else {
            self = .unavailable
            return
        }
        guard isMuted != true, volume > 0 else {
            self = .muted
            return
        }
        switch volume {
        case ...0.2:
            self = .oneWave
        case ...0.4:
            self = .twoWaves
        case ...0.6:
            self = .threeWaves
        case ...0.8:
            self = .fourWaves
        default:
            self = .fiveWaves
        }
    }

    package var solidArcCount: Int {
        switch self {
        case .unavailable, .muted:
            0
        case .oneWave, .twoWaves:
            1
        case .threeWaves, .fourWaves:
            2
        case .fiveWaves:
            3
        }
    }

    package var ghostArcCount: Int {
        switch self {
        case .twoWaves, .fourWaves:
            1
        default:
            0
        }
    }
}
