//
// Szkolny iOS — port aplikacji Szkolny.eu
// Copyright (C) Kuba Szczodrzyński i współtwórcy Szkolny.eu (oryginał na Androida)
// Licencja: GNU GPLv3
//
// Odpowiednik `DataVulcan.kt`: akcesory danych logowania (`loginStore`) i danych ucznia
// (`profile.studentData`) używanych przez moduł Vulcan.
//

import Foundation
import SzkolnyKit
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

final class VulcanSession {
    let data: SyncData

    /// Semestr wymuszony na czas synchronizacji 1. semestru (zamiast modyfikować zapisany profil).
    var semesterOverride: (id: Int, number: Int)?

    /// Symbol podany podczas pierwszego logowania (gdy nie ma jeszcze profilu).
    private var memorySymbol: String?

    init(_ data: SyncData) {
        self.data = data
    }

    var profile: Profile? { data.profile }

    // MARK: Pomocnicze — dane ucznia

    private func studentString(_ key: String) -> String? { data.profile?.getStudentData(key) }
    private func studentInt(_ key: String) -> Int { data.profile?.getStudentData(key, default: 0) ?? 0 }
    private func putStudent(_ key: String, _ value: String?) { data.profile?.putStudentData(key, value) }
    private func putStudent(_ key: String, _ value: Int) { data.profile?.putStudentData(key, value) }

    // MARK: Dane ucznia

    /// Symbol klienta UONET+ (np. `powiatwulkanowy`).
    var symbol: String? {
        get { memorySymbol ?? studentString("symbol") }
        set { memorySymbol = newValue; putStudent("symbol", newValue) }
    }
    /// Symbol jednostki (szkoły), np. `000088`.
    var schoolSymbol: String? {
        get { studentString("schoolSymbol") }
        set { putStudent("schoolSymbol", newValue) }
    }
    /// Skrócona nazwa szkoły.
    var schoolShort: String? {
        get { studentString("schoolShort") }
        set { putStudent("schoolShort", newValue) }
    }
    /// Kod szkoły: `symbol_schoolSymbol`.
    var schoolCode: String? {
        get { studentString("schoolName") }
        set { putStudent("schoolName", newValue) }
    }
    var studentId: Int {
        get { studentInt("studentId") }
        set { putStudent("studentId", newValue) }
    }
    var studentLoginId: Int {
        get { studentInt("studentLoginId") }
        set { putStudent("studentLoginId", newValue) }
    }
    var studentClassId: Int {
        get { studentInt("studentClassId") }
        set { putStudent("studentClassId", newValue) }
    }
    var studentSemesterId: Int {
        get { semesterOverride?.id ?? studentInt("studentSemesterId") }
        set { putStudent("studentSemesterId", newValue) }
    }
    var studentSemesterNumber: Int {
        get { semesterOverride?.number ?? studentInt("studentSemesterNumber") }
        set { putStudent("studentSemesterNumber", newValue) }
    }
    var studentUnitId: Int {
        get { studentInt("studentUnitId") }
        set { putStudent("studentUnitId", newValue) }
    }
    var studentConstituentId: Int {
        get { studentInt("studentConstituentId") }
        set { putStudent("studentConstituentId", newValue) }
    }
    var semester1Id: Int {
        get { studentInt("semester1Id") }
        set { putStudent("semester1Id", newValue) }
    }
    var semester2Id: Int {
        get { studentInt("semester2Id") }
        set { putStudent("semester2Id", newValue) }
    }
    var hebeContext: String? {
        get { studentString("hebeContext") }
        set { putStudent("hebeContext", newValue) }
    }
    var messageBoxKey: String? {
        get { studentString("messageBoxKey") }
        set { putStudent("messageBoxKey", newValue) }
    }
    var messageBoxName: String? {
        get { studentString("messageBoxName") }
        set { putStudent("messageBoxName", newValue) }
    }

    // MARK: Dane logowania

    /// Mapy `symbol → wartość` (Android zapisuje je jako JSON w tekście; tu jako obiekt — odczyt obsługuje oba).
    private func loginMap(_ key: String) -> [String: String] {
        let value: JSON?
        if case .string(let s)? = data.loginStore.data[key] {
            value = try? JSON.parse(s)
        } else {
            value = data.loginStore.data[key]
        }
        var map: [String: String] = [:]
        for (k, v) in value?.objectValue ?? [:] {
            if let s = v.stringValue { map[k] = s }
        }
        return map
    }

    private func putLoginMap(_ key: String, _ map: [String: String]) {
        data.loginStore.putLoginData(key, JSON.object(map.mapValues { JSON.string($0) }))
    }

    /// Token rejestracji urządzenia (po rejestracji zostają tylko 3 pierwsze znaki — prefiks adresu API).
    var apiToken: [String: String] {
        get { loginMap("apiToken") }
        set { putLoginMap("apiToken", newValue) }
    }
    /// PIN rejestracji (usuwany po rejestracji).
    var apiPin: [String: String] {
        get { loginMap("apiPin") }
        set { putLoginMap("apiPin", newValue) }
    }
    var hebePublicKey: String? {
        get { data.loginStore.getLoginData("hebePublicKey") }
        set { data.loginStore.putLoginData("hebePublicKey", newValue) }
    }
    var hebePrivateKey: String? {
        get { data.loginStore.getLoginData("hebePrivateKey") }
        set { data.loginStore.putLoginData("hebePrivateKey", newValue) }
    }
    var hebePublicHash: String? {
        get { data.loginStore.getLoginData("hebePublicHash") }
        set { data.loginStore.putLoginData("hebePublicHash", newValue) }
    }

    func isHebeLoginValid() -> Bool {
        !(hebePublicKey ?? "").isEmpty && !(hebePrivateKey ?? "").isEmpty && !(symbol ?? "").isEmpty
    }

    /// Przenosi dane z formularza logowania (`symbol`, `deviceToken`, `devicePin`) do docelowych kluczy.
    func copyFromLoginStore() {
        if let s = data.loginStore.getLoginData("symbol") {
            symbol = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            data.loginStore.removeLoginData("symbol")
        }
        if let token = data.loginStore.getLoginData("deviceToken") {
            var map = apiToken
            map[symbol ?? ""] = token.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            apiToken = map
            data.loginStore.removeLoginData("deviceToken")
        }
        if let pin = data.loginStore.getLoginData("devicePin") {
            var map = apiPin
            map[symbol ?? ""] = pin.trimmingCharacters(in: .whitespacesAndNewlines)
            apiPin = map
            data.loginStore.removeLoginData("devicePin")
        }
    }

    // MARK: Adres API

    /// Adres API klienta, np. `https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/`.
    var apiUrl: String? {
        guard let symbol else { return data.loginStore.getLoginData("apiUrl") }
        let prefix = apiToken[symbol].map { String($0.prefix(3)) }
        if let url = VulcanApi.baseUrl(forTokenPrefix: prefix) {
            return "\(url)/\(symbol)/"
        }
        return data.loginStore.getLoginData("apiUrl")
    }

    /// Adres API szkoły, np. `https://lekcjaplus.vulcan.net.pl/powiatwulkanowy/000088/`.
    var fullApiUrl: String? {
        guard let apiUrl, let schoolSymbol else { return nil }
        return "\(apiUrl)\(schoolSymbol)/"
    }

    // MARK: Urządzenie

    /// Identyfikator urządzenia (odpowiednik `app.deviceId`) — losowy, zapisany w danych logowania.
    var deviceId: String {
        if let id = data.loginStore.getLoginData("deviceId"), !id.isEmpty { return id }
        var bytes = [UInt8](repeating: 0, count: 8)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        let id = bytes.map { String(format: "%02x", $0) }.joined()
        data.loginStore.putLoginData("deviceId", id)
        return id
    }

    /// `SelfIdentifier` wysyłany przy rejestracji (`DataVulcan.buildDeviceId`).
    func buildDeviceId() -> String {
        VulcanSession.buildDeviceId(deviceId: deviceId, loginStoreId: data.loginStore.id, symbol: symbol)
    }

    static func buildDeviceId(deviceId: String, loginStoreId: Int, symbol: String?) -> String {
        let padded = Array(String(repeating: "0", count: max(0, 16 - deviceId.count)) + deviceId)
        let storeId = String(loginStoreId, radix: 16)
        let storeIdPadded = String(repeating: "0", count: max(0, 4 - storeId.count)) + storeId
        let symbolHash = symbol.map { String(String(crc16($0), radix: 16).prefix(2)) } ?? "00"
        return String(padded[0..<8]) + "-" + String(padded[8..<12]) + "-" + String(padded[12..<16]) +
            "-" + storeIdPadded + "-" + symbolHash + "6f72616e7a"
    }

    /// CRC16 jak `String.crc16()` z aplikacji na Androida (wynik + 32768).
    static func crc16(_ s: String) -> Int {
        var crc = 0xFFFF
        for unit in s.utf16 {
            crc = ((crc >> 8) | (crc << 8)) & 0xffff
            crc ^= Int(unit) & 0xff
            crc ^= (crc & 0xff) >> 4
            crc ^= (crc << 12) & 0xffff
            crc ^= ((crc & 0xff) << 5) & 0xffff
        }
        crc &= 0xffff
        return crc + 32768
    }

    /// Model urządzenia (`Build.MODEL`): identyfikator sprzętu z `uname` (np. `iPhone15,2`).
    static let deviceModel: String = {
        var u = utsname()
        guard uname(&u) == 0 else { return "iPhone" }
        let machine = withUnsafeBytes(of: &u.machine) { raw -> String in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        #if os(iOS)
        return machine.isEmpty ? "iPhone" : machine
        #else
        return "iPhone"
        #endif
    }()

    /// Nazwa urządzenia widoczna na stronie dziennika (`VULCAN_API_DEVICE_NAME`).
    static var deviceName: String {
        let base = VulcanApi.deviceNamePrefix + deviceModel
        let maxLength = 50 - VulcanApi.deviceNameSuffix.count
        return String(base.prefix(maxLength)) + VulcanApi.deviceNameSuffix
    }

    // MARK: Token Firebase

    /// Token FCM wysyłany w kopercie zapytań. Aplikacja iOS nie ma tokenu FCM aplikacji Dzienniczek+, więc —
    /// jeśli nie podano go w `VulcanEdziennik.firebaseToken` — używany jest stały, losowy token zastępczy.
    var firebaseToken: String {
        if let t = VulcanEdziennik.firebaseToken, !t.isEmpty { return t }
        if let t = data.loginStore.getLoginData("hebeFirebaseToken"), !t.isEmpty { return t }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        func random(_ n: Int) -> String { String((0..<n).map { _ in alphabet.randomElement()! }) }
        let t = random(22) + ":APA91b" + random(134)
        data.loginStore.putLoginData("hebeFirebaseToken", t)
        return t
    }

    /// Czy trzeba (ponownie) włączyć powiadomienia push — tylko, gdy aplikacja podała prawdziwy token FCM.
    var shouldConfigurePush: Bool {
        guard let token = VulcanEdziennik.firebaseToken, !token.isEmpty else { return false }
        return data.profile?.getStudentData("hebePushToken") != token
    }
}
