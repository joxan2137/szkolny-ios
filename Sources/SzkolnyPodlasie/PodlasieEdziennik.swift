//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
import SzkolnyKit

// TODO: port modułu e-dziennika (Podlasie) — tymczasowa implementacja.
public final class PodlasieEdziennik: Edziennik {
    public init() {}
    public static let loginType: LoginType = .podlasie
    public static let loginModes: [LoginModeInfo] = []
    public func firstLogin(_ data: SyncData) async throws { throw ApiError(.notSupported) }
    public func sync(_ data: SyncData, features: Set<FeatureType>) async throws { throw ApiError(.notSupported) }
}
