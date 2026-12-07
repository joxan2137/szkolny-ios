//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
@_exported import SzkolnyKit
import SzkolnyLibrus
import SzkolnyVulcan
import SzkolnyMobidziennik
import SzkolnyPodlasie
import SzkolnyUsos

/// Rejestruje wszystkie moduły e-dzienników. Wywołaj raz przy starcie aplikacji.
public enum SzkolnyEdziennik {
    public static func registerAll() {
        EdziennikRegistry.register(LibrusEdziennik.self)
        EdziennikRegistry.register(VulcanEdziennik.self)
        EdziennikRegistry.register(MobidziennikEdziennik.self)
        EdziennikRegistry.register(PodlasieEdziennik.self)
        EdziennikRegistry.register(UsosEdziennik.self)
        EdziennikRegistry.register(DemoEdziennik.self)
    }
}
