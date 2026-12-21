import Foundation
import UIKit
import PDFKit
import ZIPFoundation

struct ImportJob: Codable {
    var book: String
    var chunks: [String]
    var keyChunks: [String]
    var next = 0
    var nextKey = 0
    var keys: [String: String] = [:]
    var pdf: String? = nil
}

struct Flex: Decodable {
    var s: String
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let x = try? c.decode(String.self) { s = x }
        else if let n = try? c.decode(Int.self) { s = String(n) }
        else { s = "" }
    }
}

struct RawQ: Decodable {
    var test: Flex?
    var no: Flex?
    var group: Flex?
    var passage: String?
    var stem: String?
    var options: [String]?
    var answer: Flex?
    var topic: String?
    var figure: [Double]?
}

extension String {
    func count(of pattern: String) -> Int {
        (try? NSRegularExpression(pattern: pattern))?.numberOfMatches(in: self, range: NSRange(startIndex..., in: self)) ?? 0
    }
}

final class Importer: ObservableObject {
    @Published var status = "Hazır"
    @Published var running = false
    @Published var progress = 0.0
    @Published var found = 0
    @Published var job: ImportJob?
    @Published var queue: [ImportJob] = []
    private var task: Task<Void, Never>?
    private let queueURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("\(AppConfig.id)_queue.json")
    private var store: Store?
    private let jobURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("\(AppConfig.id)_importjob.json")

    @MainActor func attach(_ s: Store) {
        guard store == nil else { return }
        store = s
        if let d = try? Data(contentsOf: queueURL), let x = try? JSONDecoder().decode([ImportJob].self, from: d) { queue = x }
        if let d = try? Data(contentsOf: jobURL), let j = try? JSONDecoder().decode(ImportJob.self, from: d) {
            job = j
            status = "Yarım kalan tarama var"
            update()
        }
    }

    // MARK: Dosyadan metin çıkarma
    static func pages(of url: URL) throws -> [String] {
        if url.pathExtension.lowercased() == "pdf" {
            guard let d = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
            return (0..<d.pageCount).map { d.page(at: $0)?.string ?? "" }
        }
        guard let ar = Archive(url: url, accessMode: .read), let e = ar["word/document.xml"] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var data = Data()
        _ = try ar.extract(e) { data.append($0) }
        var s = String(decoding: data, as: UTF8.self)
        s = s.replacingOccurrences(of: "</w:p>", with: "\n")
            .replacingOccurrences(of: "<w:tab/>", with: " ")
            .replacingOccurrences(of: "<w:br/>", with: "\n")
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        var pages: [String] = []
        var cur = ""
        for l in s.components(separatedBy: "\n") {
            cur += l + "\n"
            if cur.count > 3000 { pages.append(cur); cur = "" }
        }
        if !cur.isEmpty { pages.append(cur) }
        return pages
    }

    static func chunk(_ pages: [String], limit: Int = 9000) -> [String] {
        var out: [String] = []
        var cur = ""
        for p in pages {
            if cur.count + p.count > limit && !cur.isEmpty {
                out.append(cur)
                cur = String(cur.suffix(1200)) + "\n"   // sayfa sınırında kesilen soru için örtüşme
            }
            cur += p + "\n"
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    static func cleanName(_ n: String) -> String {
        n.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").joined(separator: " ")
    }

    @MainActor func prepare(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let pages = try? Self.pages(of: url) else { status = "Dosya okunamadı"; return }
        var q: [String] = [], k: [String] = []
        var empty = 0
        // Matematik PDF'leri sayfa görüntüsü olarak taranır: şekiller ve formüller korunur.
        var pdf: String? = nil
        if AppConfig.id == "matematik" && url.pathExtension.lowercased() == "pdf" {
            let n = UUID().uuidString + ".pdf"
            if (try? FileManager.default.copyItem(at: url, to: Figures.file(n))) != nil { pdf = n }
        }
        for (i, p) in pages.enumerated() {
            if pdf != nil {
                if p.count(of: #"\b\d{1,3}\s*[-–.:)]?\s*[A-E]\b"#) >= 8 && p.count(of: #"[A-E]\s*\)"#) < 2 { k.append(p) }
                else { q.append(String(i)) }
                continue
            }
            if p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { empty += 1; continue }
            let opts = p.count(of: #"(?m)^\s*\(?[A-E]\s*[\)\.]"#)
            let keyish = p.count(of: #"\b\d{1,3}\s*[-–.:)]?\s*[A-E]\b"#)
            if opts >= 2 { q.append(p) } else if keyish >= 8 { k.append(p) }
        }
        let name = Self.cleanName(url.deletingPathExtension().lastPathComponent)
        let new = ImportJob(book: name, chunks: pdf == nil ? Self.chunk(q) : q, keyChunks: Self.chunk(k), pdf: pdf)
        if job != nil { queue.append(new); save(); status = "\(name) sıraya alındı (\(queue.count) dosya bekliyor)"; return }
        job = new
        save()
        status = "\(name): \(job!.chunks.count) soru parçası, \(job!.keyChunks.count) anahtar parçası" + (empty > 0 ? " · \(empty) boş (taranmış) sayfa atlandı" : "")
    }

    private var pausedKey: String { "\(AppConfig.id)_scanPaused" }

    /// Uygulamaya dönüldüğünde, kullanıcı duraklatmadıysa kaldığı yerden sürer.
    @MainActor func resume() {
        if !UserDefaults.standard.bool(forKey: pausedKey) { start() }
    }

    @MainActor func start() {
        guard task == nil, job != nil else { return }
        UserDefaults.standard.set(false, forKey: pausedKey)
        AudioHub.shared.keepAlive(true)
        running = true
        task = Task { @MainActor in
            await self.run()
            AudioHub.shared.keepAlive(false)
            self.running = false
            self.task = nil
        }
    }
    @MainActor func pause() { task?.cancel(); status = "Duraklatıldı"; UserDefaults.standard.set(true, forKey: pausedKey) }
    @MainActor func discard() {
        task?.cancel(); job = nil; queue = []; save(); progress = 0; status = "Hazır"
        try? FileManager.default.removeItem(at: jobURL)
    }

    private func save() {
        if let j = job, let d = try? JSONEncoder().encode(j) { try? d.write(to: jobURL, options: .atomic) }
        if let d = try? JSONEncoder().encode(queue) { try? d.write(to: queueURL, options: .atomic) }
        store?.save()
    }
    @MainActor private func update() {
        guard let j = job else { return }
        progress = Double(j.next + j.nextKey) / Double(max(1, j.chunks.count + j.keyChunks.count))
        found = store?.db.questions.filter { $0.source == j.book }.count ?? 0
    }

    // MARK: Tarama döngüsü (limit dolunca yedek modele geçer, bekler, kaldığı yerden sürer)
    @MainActor private func run() async {
        let key = Keychain.get()
        guard !key.isEmpty else { status = "Önce Gemini anahtarını kaydet"; return }
        var models: [String] = []
        var mi = 0, fails = 0, rounds = 0
        while !Task.isCancelled {
            guard let j = job else { return }
            if j.next >= j.chunks.count && j.nextKey >= j.keyChunks.count { finish(); continue }
            if models.isEmpty {
                do {
                    models = try await Gemini.models(key: key); mi = 0
                    if models.isEmpty { status = "Bu anahtarda kullanılabilir Gemini modeli yok"; return }
                } catch { await wait(60, "Modeller alınamadı (internet veya anahtar)") }
                continue
            }
            let isKey = j.next >= j.chunks.count
            let text = isKey ? j.keyChunks[j.nextKey] : j.chunks[j.next]
            let page = isKey || j.pdf == nil ? nil : Figures.render(j.pdf!, Int(text) ?? 0)
            status = "Taranıyor (\(models[mi])) · \(j.book) · \(isKey ? "cevap anahtarı" : "sorular")"
            do {
                let out = try await Gemini.generate(model: models[mi], key: key, prompt: isKey ? Self.keyPrompt(text) : Self.qPrompt(page == nil ? text : Self.imageNote),
                                                    image: page?.jpegData(compressionQuality: 0.8))
                if Task.isCancelled { break }
                if (try? JSONDecoder().decode([RawQ].self, from: Self.json(out))) == nil && fails < 2 {
                    fails += 1; continue
                }
                if isKey { absorbKeys(out); job?.nextKey += 1 } else { addQuestions(out, book: j.book, page: page); applyKeys(); job?.next += 1 }
                fails = 0; rounds = 0
                save(); update()
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            } catch let e as GeminiError where e.rate || e.code == 404 || e.code == 400 {
                if !e.rate {
                    models.remove(at: mi); mi = 0
                    if models.isEmpty { await wait(300, "Kullanılabilir model yok") }
                    continue
                }
                if mi + 1 < models.count { mi += 1; continue }
                mi = 0; rounds += 1
                await wait(rounds <= 3 ? 65 : 900, "Limit doldu")
            } catch {
                fails += 1
                await wait(min(30 * fails, 600), "Bağlantı hatası")
            }
        }
        if job != nil { status = "Duraklatıldı" }
    }

    @MainActor private func wait(_ secs: Int, _ why: String) async {
        for s in stride(from: secs, to: 0, by: -1) {
            if Task.isCancelled { return }
            status = "\(why) · \(s / 60) dk \(s % 60) sn sonra tekrar"
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    @MainActor private func finish() {
        applyKeys()
        update()
        let b = job?.book ?? ""
        let all = store?.db.questions.filter { $0.source == b } ?? []
        let pend = all.filter { $0.answer == nil }.count
        let unk = all.filter { $0.topic == "Belirsiz" }.count
        status = "Bitti: \(all.count) soru · \(pend) cevapsız · \(unk) belirsiz konu (Kaynaklar'dan düzelt)"
        if let f = job?.pdf { try? FileManager.default.removeItem(at: Figures.file(f)) }
        job = nil; progress = 1
        try? FileManager.default.removeItem(at: jobURL)
        if !queue.isEmpty { job = queue.removeFirst(); progress = 0 }
        save()
    }

    // MARK: Ayrıştırma
    static func json(_ s: String) -> Data {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = t.firstIndex(of: "[") { t = String(t[a...]) }
        if let b = t.lastIndex(of: "]") { t = String(t[...b]) }
        else if let r = t.range(of: "}", options: .backwards) { t = String(t[..<r.upperBound]) + "]" }
        return Data(t.utf8)
    }
    static func sig(_ stem: String, _ opts: [String]) -> String {
        String((stem + opts.joined()).lowercased().filter { $0.isLetter || $0.isNumber }.prefix(220))
    }
    static func idx(_ a: String?) -> Int? {
        guard let c = a?.trimmingCharacters(in: .whitespaces).uppercased().first else { return nil }
        return ["A", "B", "C", "D", "E"].firstIndex(of: String(c))
    }
    static func norm(_ t: String) -> String {
        t.lowercased().filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "0+(\\d)", with: "$1", options: .regularExpression)
    }

    @MainActor private func addQuestions(_ out: String, book: String, page: UIImage?) {
        guard let st = store, let items = try? JSONDecoder().decode([RawQ].self, from: Self.json(out)) else { return }
        var existing = Set(st.db.questions.map { Self.sig($0.stem, $0.options) + ($0.figure == nil ? "" : "#\($0.test ?? "")\($0.no ?? 0)") })
        for r in items {
            guard let stem = r.stem, let opts = r.options, opts.count >= 4, opts.count <= 5, !stem.isEmpty else { continue }
            let hasFig = page != nil && r.figure?.count == 4
            let sig = Self.sig(stem, opts) + (hasFig ? "#\(r.test?.s ?? "")\(Int(r.no?.s ?? "") ?? 0)" : "")
            let ans = Self.idx(r.answer?.s)
            if existing.contains(sig) {   // aynı soru ikinci kez gelirse kopya eklenmez, cevap boşsa doldurulur
                if let a = ans, a < opts.count,
                   let i = st.db.questions.firstIndex(where: { Self.sig($0.stem, $0.options) == sig && $0.answer == nil }) {
                    st.db.questions[i].answer = a
                }
                continue
            }
            existing.insert(sig)
            let topic = AppConfig.scanTopics.contains(r.topic ?? "") ? r.topic! : "Belirsiz"
            let g = (r.group?.s ?? "").isEmpty ? nil : "\(book)|\(r.group!.s)"
            let p = (r.passage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let qid = stableHash(book + sig)
            let fig = hasFig ? Figures.crop(page!, r.figure!, name: qid) : nil
            st.db.questions.append(Question(
                id: qid, source: book, topic: topic, group: g,
                passage: p.isEmpty ? nil : p, stem: stem, options: opts,
                answer: (ans != nil && ans! < opts.count) ? ans : nil,
                test: r.test?.s, no: Int(r.no?.s ?? ""), figure: fig))
        }
        st.save()
    }

    @MainActor private func absorbKeys(_ out: String) {
        guard let items = try? JSONDecoder().decode([RawQ].self, from: Self.json(out)) else { return }
        for r in items {
            guard let a = r.answer?.s, let n = Int(r.no?.s ?? "") else { continue }
            job?.keys[Self.norm(r.test?.s ?? "") + "|" + String(n)] = a
        }
        applyKeys()
    }

    /// Cevap anahtarını "test etiketi + soru no" ile eşleştirir. Eşleşmeyen veya geçersiz cevap kaydedilmez (soru havuza girmez).
    @MainActor private func applyKeys() {
        guard let st = store, let j = job else { return }
        for i in st.db.questions.indices where st.db.questions[i].source == j.book && st.db.questions[i].answer == nil {
            let q = st.db.questions[i]
            guard let n = q.no else { continue }
            let a = j.keys[Self.norm(q.test ?? "") + "|" + String(n)] ?? j.keys["|" + String(n)]
            if let idx = Self.idx(a), idx < q.options.count { st.db.questions[i].answer = idx }
        }
        st.save()
    }

    // MARK: Gemini komutları
    static let imageNote = """
    Metin yerine ekteki sayfa görüntüsünü oku. Matematik ifadelerini düz metin ve Unicode ile (√, ², π, kesir için a/b) yaz.
    Sorunun şekli, grafiği veya tablosu varsa o soruya "figure": [ymin, xmin, ymax, xmax] ekle (sayfaya göre 0-1000). Kutu yalnızca şekli, üzerindeki tüm yazılarla birlikte kapsasın. Şekil yoksa "figure": null.
    Sayfada soru yoksa [] döndür.
    """
    static func qPrompt(_ text: String) -> String {
        """
        Sen bir \(AppConfig.examName) \(AppConfig.subject) sorusu ayıklama asistanısın. Aşağıdaki metindeki sınav sorularını OLDUĞU GİBİ çıkar. Soruyu çözme, cevabı tahmin etme.
        KURALLAR:
        - Metni, noktalamayı ve şıkları aynen kopyala. Filigran, sayfa numarası, reklam, kapak ve açıklama bilgilerini alma.
        - Yalnızca soru kökü ve şıkları tam olan soruları ver, yarım kalanı atla.
        - "test": sorunun ait olduğu test/deneme başlığı (örn "Test 3"), bilinmiyorsa "".
        - "no": sorunun numarası (sayı).
        - Ortak metne bağlı birden fazla soru varsa her soruya aynı "group" değerini ver ve ortak metni "passage" alanına yaz.
        - "options": 5 şık, başındaki "A)" gibi harfler OLMADAN.
        - "answer": cevap metinde açıkça yazıyorsa harf (A-E), yoksa null.
        - "topic": tam olarak şunlardan biri, hiçbiri uymazsa "Belirsiz": \(AppConfig.scanTopics.joined(separator: " | ")). Konuyu paragraftan değil soru kökünden belirle.
        \(AppConfig.stemRule)
        ÇIKTI: yalnızca JSON dizi: [{"test":"","no":1,"group":null,"passage":"","stem":"","options":["","","","",""],"answer":null,"topic":""}]
        METİN:
        \(text)
        """
    }
    static func keyPrompt(_ text: String) -> String {
        """
        Aşağıdaki metin bir cevap anahtarıdır. Test/deneme başlığına göre her cevabı çıkar. Görünmeyen cevabı yazma, tahmin etme.
        ÇIKTI: yalnızca JSON dizi: [{"test":"Test 1","no":1,"answer":"D"}]
        METİN:
        \(text)
        """
    }
}
