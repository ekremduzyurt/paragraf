import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct Run: Identifiable { let id = UUID(); let pool: [Question] }

struct RootView: View {
    @StateObject private var store = Store()
    @StateObject private var imp = Importer()
    @State private var splash = true
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            Home()
            if splash { Splash { withAnimation { splash = false } }.transition(.opacity).zIndex(1) }
        }
        .environmentObject(store)
        .environmentObject(imp)
        .preferredColorScheme(.light)
        .tint(AppConfig.accent)
        .onAppear { imp.attach(store); imp.resume(); UIApplication.shared.isIdleTimerDisabled = true }
        .onChange(of: phase) { p in if p == .active { imp.resume(); UIApplication.shared.isIdleTimerDisabled = true } else if p == .background { store.save() } }
    }
}

struct Splash: View {
    var done: () -> Void
    @State private var p = 0.0
    @State private var show = false
    var body: some View {
        ZStack {
            Paper.bg.ignoresSafeArea()
            VStack(spacing: 22) {
                RoundedRectangle(cornerRadius: 40).fill(AppConfig.accent).frame(width: 140, height: 140)
                    .overlay(Image(systemName: AppConfig.symbol).font(.system(size: 62, weight: .bold)).foregroundColor(.white))
                    .shadow(color: AppConfig.accent.opacity(0.3), radius: 16, y: 10)
                    .scaleEffect(show ? 1 : 0.2)
                    .rotationEffect(.degrees(show ? 0 : -180))
                Group {
                    Text(AppConfig.name).font(.system(size: 38, weight: .heavy, design: .rounded)).tracking(5)
                        .foregroundColor(AppConfig.dark)
                    (Text("Product by ") + Text("EKREM DÜZYURT").bold().foregroundColor(AppConfig.dark))
                        .font(.footnote).foregroundColor(.gray)
                }
                .opacity(show ? 1 : 0).offset(y: show ? 0 : 30)
                ProgressView(value: p).tint(AppConfig.accent).frame(width: 200).padding(.top, 20)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) { show = true }
            withAnimation(.linear(duration: 1.8)) { p = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { done() }
        }
    }
}

/// Kaynak tarama yükleme barı
struct ScanBar: View {
    @EnvironmentObject var imp: Importer
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: imp.progress).tint(AppConfig.accent)
            Text(imp.progress >= 1 ? "%100 · Kaynak tarandı ✓" : "%\(Int(imp.progress * 100)) taranıyor · \(imp.found) soru").font(.subheadline.bold())
            Text(imp.status).font(.caption).foregroundColor(.secondary)
            if !imp.queue.isEmpty { Text("Sırada \(imp.queue.count) dosya").font(.caption) }
        }
    }
}

struct Row: View {
    let icon: String, title: String, sub: String
    var primary = false
    var badge = 0
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3.bold()).foregroundColor(AppConfig.accent)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(primary ? .title3.bold() : .headline)
                Text(sub).font(.caption)
            }
            Spacer()
            if badge > 0 {
                Text("\(badge)").font(.footnote.bold()).foregroundColor(.white)
                    .frame(minWidth: 28, minHeight: 28).padding(.horizontal, 4).background(Capsule().fill(Color.red))
            }
            Image(systemName: "chevron.right").font(.footnote.bold())
        }
        .padding(14)
        .foregroundColor(primary ? .white : .primary)
        .background(RoundedRectangle(cornerRadius: 28).fill(primary ? AppConfig.accent : Paper.card))
    }
}

struct Home: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var imp: Importer
    @AppStorage("dailyGoal") private var goal = 30
    @AppStorage("examTS") private var examTS = 0.0
    private var days: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: Date(timeIntervalSince1970: examTS)).day ?? 0)
    }
    private func card(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.caption).foregroundColor(.secondary)
            Text(v).font(.title3.bold())
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Paper.card))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    HStack {
                        Text(AppConfig.name).font(.system(size: 26, weight: .heavy, design: .rounded)).tracking(2).foregroundColor(AppConfig.dark)
                        Spacer()
                        if examTS > 0 {
                            Text("\(AppConfig.examName) · \(days) gün").font(.footnote.bold())
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(AppConfig.accent.opacity(0.12))).foregroundColor(AppConfig.dark)
                        }
                    }
                    if imp.job != nil || imp.progress > 0 { ScanBar() }
                    HStack(spacing: 12) {
                        card("Bugünkü hedef", "\(store.today()) / \(goal)")
                        card("Seri", "\(store.streak) gün")
                    }
                    NavigationLink { PickView() } label: { Row(icon: "play.fill", title: "Çözmeye Başla", sub: "Karışık ya da konuya göre", primary: true) }
                    NavigationLink { DoneView() } label: { Row(icon: "checkmark.circle", title: "Başardıklarım", sub: "Doğru çözdüğün sorular") }
                    NavigationLink { ReviewView() } label: { Row(icon: "arrow.triangle.2.circlepath", title: "Tekrar Edeceklerim", sub: "Yanlış, boş ve yavaş çözdüklerin", badge: store.due.count) }
                    NavigationLink { StatsView() } label: { Row(icon: "chart.bar", title: "Gelişimim", sub: "İstatistik ve oturumlar") }
                    NavigationLink { SourcesView() } label: { Row(icon: "books.vertical", title: "Kitaplığım", sub: "Kaynaklar ve soru sayıları") }
                    NavigationLink { SettingsView() } label: { Row(icon: "gearshape", title: "Ayarlar", sub: "Gemini, süre, tema, bildirim") }
                    Text("Product by EKREM DÜZYURT").font(.caption).foregroundColor(.secondary).padding(.top, 16)
                }
                .padding(20).buttonStyle(.plain)
            }
            .background(Paper.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct PickView: View {
    @EnvironmentObject var store: Store
    @State private var sel = Set<String>()
    @State private var run: Run?
    private func count(_ t: String) -> Int { store.usable.filter { $0.topic == t }.count }
    var body: some View {
        List {
            Section {
                Button { run = Run(pool: store.usable) } label: { Label("Karışık Çöz", systemImage: "shuffle").bold() }
                    .disabled(store.usable.isEmpty)
                Button { run = Run(pool: store.usable.filter { $0.fav }) } label: { Label("Favorilerden Çöz", systemImage: "star") }
                    .disabled(!store.usable.contains { $0.fav })
                Button { run = Run(pool: store.usable.filter { $0.hard }) } label: { Label("Zor İşaretliler", systemImage: "flag") }
                    .disabled(!store.usable.contains { $0.hard })
                if store.usable.isEmpty { Text("Henüz soru yok. Ayarlar > Dosya ekle.").font(.caption).foregroundColor(.secondary) }
            }
            Section("Konular (birden fazla seçilebilir)") {
                ForEach(AppConfig.topics, id: \.self) { t in
                    Button {
                        if sel.contains(t) { sel.remove(t) } else { sel.insert(t) }
                    } label: {
                        HStack {
                            Image(systemName: sel.contains(t) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(t == "Sözel Mantık" ? Color(red: 0.055, green: 0.486, blue: 0.525) : AppConfig.accent)
                            Text(t).foregroundColor(.primary)
                            Spacer()
                            Text("\(count(t))").foregroundColor(.secondary)
                        }
                    }
                }
            }
            if !sel.isEmpty {
                Section { Button("Seçilenlerden Başla") { run = Run(pool: store.usable.filter { sel.contains($0.topic) }) }.bold() }
            }
        }
        .navigationTitle("Çözmeye Başla")
        .fullScreenCover(item: $run) { SolveView(pool: $0.pool) }
    }
}

struct QRow: View {
    let q: Question
    var extra = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(q.stem.isEmpty ? (q.passage ?? "") : q.stem).lineLimit(2)
            Text("\(q.topic) · \(q.source)\(extra)").font(.caption).foregroundColor(.secondary)
        }
    }
}

struct DoneView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let ids = Set(store.db.attempts.filter { $0.correct }.map { $0.qid })
        List(store.db.questions.filter { ids.contains($0.id) }) { QRow(q: $0) }
            .navigationTitle("Başardıklarım")
            .overlay { if ids.isEmpty { Text("Henüz doğru çözdüğün soru yok").foregroundColor(.secondary) } }
    }
}

struct ReviewView: View {
    @EnvironmentObject var store: Store
    @State private var run: Run?
    var body: some View {
        List {
            Section { Button("Bunları Çöz (\(store.due.count))") { run = Run(pool: store.due) }.disabled(store.due.isEmpty).bold() }
            Section("Liste") {
                ForEach(store.due) { q in
                    QRow(q: q, extra: " · \(store.db.review[q.id]?.wrong ?? 0) kez yanlış\(store.db.review[q.id]?.slow == true ? " · yavaş" : "")")
                }
            }
        }
        .navigationTitle("Tekrar Edeceklerim")
        .fullScreenCover(item: $run) { SolveView(pool: $0.pool) }
    }
}

struct StatsView: View {
    @EnvironmentObject var store: Store
    private struct T: Identifiable { let id: String; let n: Int; let wrong: Int; let avg: Double }
    private var topics: [T] {
        let grouped: [String: [Attempt]] = Dictionary(grouping: store.db.attempts) { attempt in
            attempt.topic
        }
        let summaries: [T] = grouped.map { topic, attempts in
            let count = attempts.count
            let wrongCount = attempts.reduce(into: 0) { total, attempt in
                if !attempt.correct { total += 1 }
            }
            let totalSeconds = attempts.reduce(0.0) { total, attempt in
                total + attempt.secs
            }
            return T(id: topic, n: count, wrong: wrongCount, avg: count == 0 ? 0 : totalSeconds / Double(count))
        }
        return summaries.sorted { left, right in
            Double(left.wrong) / Double(max(1, left.n)) > Double(right.wrong) / Double(max(1, right.n))
        }
    }
    var body: some View {
        let a = store.db.attempts
        List {
            Section("Genel") {
                LabeledContent("Çözülen soru", value: "\(a.count)")
                LabeledContent("Doğru oranı", value: a.isEmpty ? "-" : "%\(a.filter { $0.correct }.count * 100 / a.count)")
                LabeledContent("Seri", value: "\(store.streak) gün")
                LabeledContent("Bugün", value: "\(store.today())")
            }
            Section("Konulara göre (en zayıf üstte)") {
                ForEach(topics) { t in
                    LabeledContent(t.id, value: "\(t.n) soru · \(t.wrong) yanlış · ort. \(Int(t.avg)) sn")
                }
            }
            Section("Oturumlar") {
                ForEach((1...max(1, store.db.session)).reversed(), id: \.self) { s in
                    let x = a.filter { $0.session == s }
                    if !x.isEmpty {
                        LabeledContent("Oturum \(s)", value: "\(fmt(Int(store.db.sessionSecs[s] ?? 0))) · \(x.count) soru · D \(x.filter { $0.correct }.count) / Y \(x.filter { !$0.correct }.count)")
                    }
                }
            }
        }
        .navigationTitle("Gelişimim")
    }
}

struct SourcesView: View {
    @EnvironmentObject var store: Store
    private var books: [String] { Array(Set(store.db.questions.map { $0.source })).sorted() }
    var body: some View {
        List {
            Section { LabeledContent("Sistemdeki toplam soru", value: "\(store.db.questions.count)") }
            Section("Kaynaklar") {
                ForEach(books, id: \.self) { b in
                    let qs = store.db.questions.filter { $0.source == b }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(b).bold()
                        Text("\(qs.count) soru · \(qs.filter { $0.answer == nil }.count) cevapsız · \(qs.filter { $0.topic == "Belirsiz" }.count) belirsiz konu")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                .onDelete { idx in
                    let names = idx.map { books[$0] }
                    store.db.questions.removeAll { names.contains($0.source) }
                    store.save()
                }
            }
            Section { NavigationLink("Belirsiz konu / cevapsız sorular") { FixView() } }
        }
        .navigationTitle("Kitaplığım")
    }
}

struct FixView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            Section("Belirsiz konu: konuya taşı") {
                ForEach(store.db.questions.filter { $0.topic == "Belirsiz" }) { q in
                    HStack {
                        QRow(q: q)
                        Menu("Taşı") { ForEach(AppConfig.scanTopics, id: \.self) { t in Button(t) { store.mutate(q.id) { $0.topic = t } } } }
                    }
                }
            }
            Section("Cevapsız: cevabı gir") {
                ForEach(store.db.questions.filter { $0.answer == nil }) { q in
                    HStack {
                        QRow(q: q)
                        Menu("Cevap") { ForEach(0..<q.options.count, id: \.self) { i in Button(["A", "B", "C", "D", "E"][i]) { store.mutate(q.id) { $0.answer = i } } } }
                    }
                }
            }
        }
        .navigationTitle("Düzelt")
    }
}

enum TestState { case idle, busy, ok, fail }

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var imp: Importer
    @AppStorage("targetSecs") private var target = 60
    @AppStorage("haptic") private var haptic = true
    @AppStorage("pencilOnly") private var pencilOnly = true
    @AppStorage("leftW") private var leftW = 460.0
    @AppStorage("fontSize") private var fontSize = 17.0
    @AppStorage("dailyGoal") private var goal = 30
    @AppStorage("examTS") private var examTS = 0.0
    @AppStorage("remindOn") private var remindOn = false
    @AppStorage("remindH") private var rh = 20
    @AppStorage("remindM") private var rm = 0
    @State private var key = Keychain.get()
    @State private var test = TestState.idle
    @State private var model = ""
    @State private var off: CGFloat = 0
    @State private var picking = false
    @State private var confirmReset = false

    private func check() async {
        withAnimation { test = .busy }
        do {
            let m = try await Gemini.models(key: key)
            model = m.first ?? ""
            withAnimation(.spring()) { test = m.isEmpty ? .fail : .ok }
        } catch {
            withAnimation(.spring()) { test = .fail }
            withAnimation(.linear(duration: 0.06).repeatCount(6, autoreverses: true)) { off = 8 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { off = 0 }
        }
    }
    private func remind() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["daily"])
        guard remindOn else { return }
        c.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let content = UNMutableNotificationContent()
            content.title = AppConfig.name
            content.body = "Bugünkü hedefine bir adım at."
            var d = DateComponents(); d.hour = rh; d.minute = rm
            c.add(UNNotificationRequest(identifier: "daily", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: d, repeats: true)))
        }
    }

    var body: some View {
        Form {
            Section("Soru Ekle (Gemini)") {
                SecureField("API anahtarı", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                HStack {
                    Link(destination: URL(string: "https://aistudio.google.com/apikey")!) { Label("Ücretsiz anahtar al", systemImage: "key") }
                    Spacer()
                    Button("Yapıştır") { key = UIPasteboard.general.string ?? key }.buttonStyle(.borderless)
                }
                HStack {
                    Button { Task { await check() } } label: {
                        HStack(spacing: 8) {
                            Group {
                                switch test {
                                case .idle: Image(systemName: "bolt.horizontal")
                                case .busy: ProgressView()
                                case .ok: Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                case .fail: Image(systemName: "xmark.circle.fill").foregroundColor(.red)
                                }
                            }.transition(.scale)
                            Text("Bağlantıyı test et")
                        }
                    }.buttonStyle(.borderless).offset(x: off)
                    Spacer()
                    Button("Kaydet") { Keychain.set(key); Task { await check() } }.buttonStyle(.borderless).bold()
                }
                if !model.isEmpty { Text("Otomatik seçilen model: \(model)").font(.caption).foregroundColor(.secondary) }
                Button { picking = true } label: { Label("Dosya ekle (PDF / Word)", systemImage: "doc.badge.plus") }
                if imp.job != nil || imp.running || imp.progress > 0 {
                    ScanBar()
                    HStack {
                        if imp.running { Button("Duraklat") { imp.pause() }.buttonStyle(.borderless) }
                        else if imp.job != nil { Button("Devam et") { imp.start() }.buttonStyle(.borderless).bold() }
                        Spacer()
                        if imp.job != nil { Button("İptal", role: .destructive) { imp.discard() }.buttonStyle(.borderless) }
                    }
                } else {
                    Text(imp.status).font(.caption).foregroundColor(.secondary)
                }
                Text("Tarama sırasında uygulamayı açık ve ekranı yanık tut. Çıkıp geri girersen ilerleme devam eder.")
                    .font(.caption2).foregroundColor(.secondary)
            }
            Section("Çözme") {
                Stepper("Hedef süre: \(target) sn", value: $target, in: 20...300, step: 5)
                Toggle("Titreşim", isOn: $haptic)
                Toggle("Sadece Apple Pencil çizsin", isOn: $pencilOnly)
                HStack { Text("Yazı boyutu"); Slider(value: $fontSize, in: 14...26, step: 1) }
                Button("Soru / çizim ayırıcısını sıfırla") { leftW = 460 }
            }
            Section("Hedef") {
                Stepper("Günlük hedef: \(goal) soru", value: $goal, in: 5...300, step: 5)
                DatePicker(AppConfig.examName + " tarihi", selection: Binding(
                    get: { examTS > 0 ? Date(timeIntervalSince1970: examTS) : Date() },
                    set: { examTS = $0.timeIntervalSince1970 }), displayedComponents: .date)
            }
            Section("Görünüm") {
            }
            Section("Bildirim") {
                Toggle("Günlük hatırlatma", isOn: $remindOn).onChange(of: remindOn) { _ in remind() }
                DatePicker("Saat", selection: Binding(
                    get: { Calendar.current.date(from: DateComponents(hour: rh, minute: rm)) ?? Date() },
                    set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); rh = c.hour ?? 20; rm = c.minute ?? 0; remind() }),
                    displayedComponents: .hourAndMinute)
            }
            Section("Veri") {
                ShareLink("Verileri dışa aktar (yedek)", item: store.url)
                Button("Tüm ilerlemeyi sıfırla", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Ayarlar")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, UTType(filenameExtension: "docx") ?? .data]) { r in
            if case .success(let u) = r { Keychain.set(key); imp.prepare(u); imp.start() }
        }
        .confirmationDialog("Çözüm geçmişi, tekrar listesi ve istatistikler silinsin mi? Sorular kalır.", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Sıfırla", role: .destructive) {
                store.db.attempts = []; store.db.review = [:]; store.db.sessionSecs = [:]; store.db.session = 0; store.save()
            }
        }
    }
}

