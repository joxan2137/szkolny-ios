//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import SzkolnyEdziennik

extension Color {
    /// Kolor z liczby ARGB (jak na Androidzie).
    init(argb: Int) {
        let c = Colors.rgb(argb)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    /// Czy na danym kolorze tekst powinien być ciemny.
    static func prefersDarkText(argb: Int) -> Bool {
        let c = Colors.rgb(argb)
        let luminance = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
        return luminance > 0.6
    }

    static func textOn(argb: Int) -> Color { prefersDarkText(argb: argb) ? .black : .white }
}

extension Date {
    init(millis: Int64) { self.init(timeIntervalSince1970: TimeInterval(millis) / 1000) }
}

enum Fmt {
    static func average(_ v: Float?) -> String {
        guard let v, v > 0 else { return "–" }
        return GradesManager.format(v)
    }

    static func dateTime(millis: Int64) -> String {
        let d = Date(millis: millis)
        let date = SDate(date: d)
        let time = STime(date: d)
        if date == .today { return "dzisiaj, \(time.stringHHmm)" }
        if date == SDate.today.adding(days: -1) { return "wczoraj, \(time.stringHHmm)" }
        if date.year == SDate.today.year { return "\(date.formattedShort), \(time.stringHHmm)" }
        return "\(date.formattedLong), \(time.stringHHmm)"
    }

    static func shortDate(millis: Int64) -> String {
        let date = SDate(date: Date(millis: millis))
        if date == .today { return STime(date: Date(millis: millis)).stringHHmm }
        if date.year == SDate.today.year { return date.stringDm }
        return date.stringDmy
    }

    static func fileSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func timeRange(_ a: STime?, _ b: STime?) -> String {
        switch (a, b) {
        case let (a?, b?): return "\(a.stringHHmm)–\(b.stringHHmm)"
        case let (a?, nil): return a.stringHHmm
        default: return ""
        }
    }
}

/// Kafelek z oceną.
struct GradeChip: View {
    let grade: Grade
    let manager: GradesManager
    var size: CGFloat = 34

    var body: some View {
        let color = manager.gradeColor(grade)
        Text(grade.name.isEmpty ? "?" : grade.name)
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(Color.textOn(argb: color))
            .frame(minWidth: size, minHeight: size)
            .padding(.horizontal, grade.name.count > 2 ? 4 : 0)
            .background(RoundedRectangle(cornerRadius: size * 0.25).fill(Color(argb: color)))
            .overlay {
                if grade.isImproved {
                    RoundedRectangle(cornerRadius: size * 0.25).stroke(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
                }
            }
            .opacity(grade.isImproved ? 0.6 : 1)
            .accessibilityLabel("Ocena \(grade.name)")
    }
}

/// Kropka „nowe”.
struct UnseenDot: View {
    var body: some View {
        Circle().fill(Color.accentColor).frame(width: 8, height: 8).accessibilityLabel("Nowe")
    }
}

/// Widok pustego stanu (zastępuje `ContentUnavailableView` dostępny od iOS 17).
struct EmptyStateView: View {
    let systemImage: String
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            if let message {
                Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// Pasek postępu synchronizacji.
struct SyncProgressBanner: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        if app.isSyncing {
            VStack(spacing: 4) {
                ProgressView(value: max(0.02, min(1, app.syncProgress?.fraction ?? 0)))
                if let text = app.syncProgress?.text {
                    Text(text).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(.bar)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Karta na ekranie głównym.
struct Card<Content: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(Color.accentColor) }
                Text(title).font(.headline)
                Spacer()
            }
            content
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }
}

/// Avatar z inicjałami.
struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 36

    var body: some View {
        Text(name.nameInitials())
            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color(argb: Colors.fromName(name))))
    }
}
