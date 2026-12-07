//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import SwiftUI
import QuickLook
import SzkolnyEdziennik

struct MessagesView: View {
    @Environment(AppState.self) private var app
    @State private var folder = Message.typeReceived
    @State private var query = ""
    @State private var compose: ComposeDraft?

    var body: some View {
        let list = app.data.messages
            .filter { folder == -1 ? $0.isStarred : $0.type == folder }
            .filter { m in
                query.isEmpty || m.subject.localizedCaseInsensitiveContains(query)
                    || (m.body ?? "").localizedCaseInsensitiveContains(query)
                    || senderLine(m).localizedCaseInsensitiveContains(query)
            }
            .sorted { $0.addedDate > $1.addedDate }
        List {
            Picker("Folder", selection: $folder) {
                Text("Odebrane").tag(Message.typeReceived)
                if app.supports(.messagesSent) { Text("Wysłane").tag(Message.typeSent) }
                Text("Oznaczone").tag(-1)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if list.isEmpty {
                ContentUnavailableView("Brak wiadomości", systemImage: "tray").listRowBackground(Color.clear)
            }
            ForEach(list) { m in
                NavigationLink { MessageDetailView(messageId: m.id) } label: { MessageRow(message: m, sender: senderLine(m)) }
                    .swipeActions(edge: .leading) {
                        Button {
                            app.updateData { d in
                                if let i = d.messages.firstIndex(where: { $0.id == m.id }) { d.messages[i].isStarred.toggle() }
                            }
                        } label: {
                            Label(m.isStarred ? "Odznacz" : "Oznacz", systemImage: m.isStarred ? "star.slash" : "star")
                        }
                        .tint(.yellow)
                    }
                    .swipeActions(edge: .trailing) {
                        if m.isReceived && !app.data.isSeen(.message, m.id) {
                            Button { app.markSeen(.message, m.id) } label: { Label("Przeczytane", systemImage: "envelope.open") }
                                .tint(.blue)
                        }
                    }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Szukaj w wiadomościach")
        .navigationTitle("Wiadomości")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { compose = ComposeDraft() } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Nowa wiadomość")
            }
        }
        .refreshable {
            await app.refresh(features: folder == Message.typeSent ? [.messagesSent] : [.messagesInbox])
        }
        .sheet(item: $compose) { draft in
            NavigationStack { ComposeMessageView(draft: draft) }
        }
    }

    private func senderLine(_ m: Message) -> String {
        if m.isSent {
            let names = app.data.recipients(of: m.id).compactMap { app.teacherName($0.id) }
            return names.isEmpty ? "(brak odbiorców)" : names.joined(separator: ", ")
        }
        return app.teacherName(m.senderId) ?? "Nieznany nadawca"
    }
}

struct MessageRow: View {
    @Environment(AppState.self) private var app
    let message: Message
    let sender: String

    var body: some View {
        let unseen = message.isReceived && !app.data.isSeen(.message, message.id)
        HStack(alignment: .top, spacing: 12) {
            InitialsAvatar(name: sender, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(sender).font(.subheadline.weight(unseen ? .bold : .medium)).lineLimit(1)
                    Spacer()
                    Text(Fmt.shortDate(millis: message.addedDate)).font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    if message.isStarred { Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption) }
                    if message.hasAttachments { Image(systemName: "paperclip").foregroundStyle(.secondary).font(.caption) }
                    Text(message.subject.isEmpty ? "(bez tematu)" : message.subject)
                        .font(.subheadline.weight(unseen ? .semibold : .regular))
                        .lineLimit(1)
                }
                if let preview = message.body?.notBlankOrNil {
                    Text(preview.htmlToPlainText).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            if unseen { UnseenDot().padding(.top, 6) }
        }
        .padding(.vertical, 2)
    }
}

struct MessageDetailView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let messageId: Int64
    @State private var loading = false
    @State private var previewURL: URL?
    @State private var downloading: Int64?
    @State private var compose: ComposeDraft?

    private var message: Message? { app.data.messages.first { $0.id == messageId } }

    var body: some View {
        ScrollView {
            if let m = message {
                VStack(alignment: .leading, spacing: 14) {
                    Text(m.subject.isEmpty ? "(bez tematu)" : m.subject).font(.title3.bold()).textSelection(.enabled)
                    header(m)
                    Divider()
                    if loading && (m.body ?? "").isEmpty {
                        HStack { ProgressView(); Text("Pobieranie wiadomości…").foregroundStyle(.secondary) }
                    }
                    if let text = m.body {
                        Text(attributed(text)).textSelection(.enabled)
                    }
                    attachments(m)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ContentUnavailableView("Wiadomość nie istnieje", systemImage: "envelope")
            }
        }
        .navigationTitle("Wiadomość")
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($previewURL)
        .toolbar {
            if let m = message {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        app.updateData { d in
                            if let i = d.messages.firstIndex(where: { $0.id == m.id }) { d.messages[i].isStarred.toggle() }
                        }
                    } label: { Image(systemName: m.isStarred ? "star.fill" : "star") }
                    Menu {
                        if m.isReceived, let sid = m.senderId {
                            Button { compose = ComposeDraft.reply(to: m, recipientId: sid, body: plain(m)) } label: {
                                Label("Odpowiedz", systemImage: "arrowshape.turn.up.left")
                            }
                        }
                        Button { compose = ComposeDraft.forward(m, body: plain(m)) } label: {
                            Label("Przekaż dalej", systemImage: "arrowshape.turn.up.right")
                        }
                        ShareLink(item: "\(m.subject)\n\n\(plain(m))") { Label("Udostępnij", systemImage: "square.and.arrow.up") }
                        if m.isReceived {
                            Button { app.updateData { $0.setSeen(.message, m.id, false) }; dismiss() } label: {
                                Label("Oznacz jako nieprzeczytaną", systemImage: "envelope.badge")
                            }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .sheet(item: $compose) { draft in NavigationStack { ComposeMessageView(draft: draft) } }
        .task {
            guard let m = message else { return }
            loading = true
            _ = await app.perform { mgr, pid in try await mgr.getMessage(profileId: pid, message: m) }
            loading = false
            app.markSeen(.message, m.id)
        }
    }

    @ViewBuilder
    private func header(_ m: Message) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if m.isReceived {
                let sender = app.teacherName(m.senderId) ?? "Nieznany nadawca"
                HStack(spacing: 10) {
                    InitialsAvatar(name: sender, size: 36)
                    VStack(alignment: .leading) {
                        Text(sender).font(.subheadline.weight(.medium))
                        Text(Fmt.dateTime(millis: m.addedDate)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(Fmt.dateTime(millis: m.addedDate)).font(.caption).foregroundStyle(.secondary)
            }
            let recipients = app.data.recipients(of: m.id)
            if !recipients.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Do:").font(.caption.bold())
                    ForEach(recipients, id: \.id) { r in
                        HStack(spacing: 4) {
                            Text(app.teacherName(r.id) ?? "Odbiorca").font(.caption)
                            if m.isSent {
                                if r.readDate > 0 {
                                    Text("· przeczytano \(Fmt.dateTime(millis: r.readDate))").font(.caption2).foregroundStyle(.green)
                                } else if r.readDate == 0 {
                                    Text("· nieprzeczytana").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func attachments(_ m: Message) -> some View {
        if let ids = m.attachmentIds, let names = m.attachmentNames, !ids.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Załączniki").font(.headline)
                ForEach(Array(ids.enumerated()), id: \.offset) { i, id in
                    let name = names[safe: i] ?? "plik"
                    Button {
                        Task { await download(m, id, name) }
                    } label: {
                        HStack {
                            Image(systemName: "doc")
                            VStack(alignment: .leading) {
                                Text(name).lineLimit(2).multilineTextAlignment(.leading)
                                if let size = m.attachmentSizes?[safe: i], size > 0 {
                                    Text(Fmt.fileSize(size)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if downloading == id { ProgressView() } else { Image(systemName: "arrow.down.circle") }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)))
                    }
                    .buttonStyle(.plain)
                    .disabled(downloading != nil)
                }
            }
        } else if m.hasAttachmentsFlag && loading {
            Label("Wczytywanie załączników…", systemImage: "paperclip").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func download(_ m: Message, _ id: Int64, _ name: String) async {
        downloading = id
        defer { downloading = nil }
        if let url = await app.perform({ mgr, pid in
            try await mgr.getAttachment(profileId: pid, owner: .message(m), attachmentId: id, attachmentName: name)
        }) {
            previewURL = url
        }
    }

    private func plain(_ m: Message) -> String { (m.body ?? "").htmlToPlainText }

    /// Treść wiadomości (HTML lub tekst) jako tekst z aktywnymi linkami.
    private func attributed(_ body: String) -> AttributedString {
        let looksLikeHTML = body.range(of: "<[a-zA-Z/][^>]*>", options: .regularExpression) != nil
        let text = looksLikeHTML ? body.htmlToPlainText : body
        var attr = AttributedString(text)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let ns = text as NSString
            for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let url = match.url, let r = Range(match.range, in: text),
                      let lower = AttributedString.Index(r.lowerBound, within: attr),
                      let upper = AttributedString.Index(r.upperBound, within: attr) else { continue }
                attr[lower..<upper].link = url
            }
        }
        return attr
    }
}

// MARK: - Nowa wiadomość

/// Szkic nowej wiadomości.
struct ComposeDraft: Identifiable {
    let id = UUID()
    var recipientIds: Set<Int64> = []
    var subject = ""
    var body = ""

    static func reply(to m: Message, recipientId: Int64, body: String) -> ComposeDraft {
        let subject = m.subject.hasPrefix("Re:") ? m.subject : "Re: \(m.subject)"
        let quoted = body.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n")
        return ComposeDraft(recipientIds: [recipientId], subject: subject,
                            body: "\n\n-----\n\(Fmt.dateTime(millis: m.addedDate)):\n\(quoted)")
    }

    static func forward(_ m: Message, body: String) -> ComposeDraft {
        let subject = m.subject.hasPrefix("Fwd:") ? m.subject : "Fwd: \(m.subject)"
        return ComposeDraft(subject: subject, body: "\n\n----- Przekazana wiadomość -----\n\(body)")
    }
}

struct ComposeMessageView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ComposeDraft
    @State private var loadingRecipients = false
    @State private var sending = false
    @State private var showPicker = false

    init(draft: ComposeDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        Form {
            Section(header: Text("Odbiorcy")) {
                ForEach(Array(draft.recipientIds), id: \.self) { id in
                    HStack {
                        Text(app.teacherName(id) ?? "Odbiorca #\(id)")
                        Spacer()
                        Button { draft.recipientIds.remove(id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                    }
                }
                Button {
                    showPicker = true
                } label: {
                    HStack {
                        Label("Dodaj odbiorców", systemImage: "person.badge.plus")
                        if loadingRecipients { Spacer(); ProgressView() }
                    }
                }
                .disabled(loadingRecipients)
            }
            Section {
                TextField("Temat", text: $draft.subject)
                TextEditor(text: $draft.body).frame(minHeight: 220)
            }
        }
        .navigationTitle("Nowa wiadomość")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(sending)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() }.disabled(sending) }
            ToolbarItem(placement: .confirmationAction) {
                if sending {
                    ProgressView()
                } else {
                    Button("Wyślij") { Task { await send() } }
                        .disabled(draft.recipientIds.isEmpty || draft.subject.trimmingCharacters(in: .whitespaces).isEmpty
                                  || draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .sheet(isPresented: $showPicker) {
            NavigationStack { RecipientPickerView(selection: $draft.recipientIds) }
        }
        .task {
            // lista odbiorców jest pobierana raz na dobę (jak w aplikacji na Androida)
            guard let p = app.profile, currentTimeMillis() - p.lastReceiversSync > 24 * 3600_000 else { return }
            loadingRecipients = true
            _ = await app.perform { m, pid in try await m.getRecipientList(profileId: pid) }
            loadingRecipients = false
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        let recipients = app.data.teachers.filter { draft.recipientIds.contains($0.id) }
        let text = draft.body
        let subject = draft.subject
        let ok: Void? = await app.perform { m, pid in
            try await m.sendMessage(profileId: pid, recipients: recipients, subject: subject, text: text)
        }
        if ok != nil {
            dismiss()
            await app.refresh(features: [.messagesSent], silent: true)
        }
    }
}

struct RecipientPickerView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: Set<Int64>
    @State private var query = ""

    var body: some View {
        let teachers = app.data.teachers
            .filter { $0.loginId != nil || $0.type != 0 || !$0.fullName.isEmpty }
            .filter { !$0.fullName.isEmpty }
            .filter { query.isEmpty || $0.fullName.localizedCaseInsensitiveContains(query) }
        let groups = Dictionary(grouping: teachers) { t in Teacher.types.first { t.isType($0) } ?? Teacher.typeOther }
        List {
            if teachers.isEmpty {
                ContentUnavailableView("Brak odbiorców", systemImage: "person.crop.circle.badge.questionmark", description: Text("Lista odbiorców nie została jeszcze pobrana."))
                    .listRowBackground(Color.clear)
            }
            ForEach(groups.keys.sorted(), id: \.self) { type in
                Section(header: Text(Teacher.typeName(type))) {
                    ForEach(groups[type]!.sorted { $0.fullNameLastFirst < $1.fullNameLastFirst }) { t in
                        Button {
                            if selection.contains(t.id) { selection.remove(t.id) } else { selection.insert(t.id) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(t.fullName).foregroundStyle(.primary)
                                    if let d = t.typeDescription?.notBlankOrNil {
                                        Text(d).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if selection.contains(t.id) { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Szukaj")
        .navigationTitle("Odbiorcy")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { dismiss() } }
        }
    }
}
