import SwiftUI

enum Reading {
    static func words(_ s: String) -> [String] { s.split(whereSeparator: { $0.isWhitespace }).map(String.init) }

    /// Stil 3 boşluk doldurma, yarım cümle ve cümle sıralama sorularında kullanılmaz.
    static func allowsFlash(_ q: Question) -> Bool {
        guard let p = q.passage, words(p).count >= 30 else { return false }
        if ["Boşluk tamamlama", "Cümle sıralama", "Sözel Mantık"].contains(q.topic) { return false }
        if p.contains("----") || p.contains("____") || p.contains("……") { return false }
        let s = q.stem.lowercased()
        return !["sırala", "boş", "getirilmeli", "getirilebilir", "devamı", "tamamla", "anlamlı bir"].contains { s.contains($0) }
    }
    static func suggestion(_ q: Question) -> Int {
        guard let p = q.passage else { return 1 }
        if !allowsFlash(q) { return words(p).count >= 60 && q.topic != "Boşluk tamamlama" && q.topic != "Cümle sıralama" ? 2 : 1 }
        return words(p).count <= 110 ? 3 : 2
    }
}

struct ModePicker: View {
    let flash: Bool
    let suggested: Int
    @AppStorage("readMode") private var mode = 1
    @AppStorage("wpm") private var wpm = 300
    var body: some View {
        VStack(spacing: 8) {
            Picker("Stil", selection: Binding(get: { mode == 3 && !flash ? 1 : mode }, set: { mode = $0 })) {
                Text("Stil 1").tag(1); Text("Stil 2").tag(2)
                if flash { Text("Stil 3").tag(3) }
            }.pickerStyle(.segmented)
            Text("Önerilen: Stil \(suggested)").font(.caption).foregroundColor(.secondary)
            if mode == 2 || (mode == 3 && flash) {
                Picker("Hız", selection: $wpm) {
                    ForEach([300, 400, 500, 600, 700], id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.segmented)
                Text("kelime / dakika").font(.caption2).foregroundColor(.secondary)
            }
        }
    }
}

/// Kelimeleri satır satır dizer.
struct Flow: Layout {
    func place(_ width: CGFloat, _ subs: Subviews) -> ([CGPoint], CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0
        var pts: [CGPoint] = []
        for s in subs {
            let z = s.sizeThatFits(.unspecified)
            if x + z.width > width && x > 0 { x = 0; y += h + 4; h = 0 }
            pts.append(CGPoint(x: x, y: y))
            x += z.width + 1; h = max(h, z.height)
        }
        return (pts, y + h)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        return CGSize(width: w, height: place(w, subviews).1)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let pts = place(b.width, subviews).0
        for (s, p) in zip(subviews, pts) {
            s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified)
        }
    }
}

/// Stil 2 (metin üzerinde ilerleyen kutu) ve Stil 3 (tek tek kelime).
struct Reader: View {
    let text: String
    let mode: Int
    let size: CGFloat
    let active: Bool
    @Binding var done: Bool
    var onWord: (Int) -> Void = { _ in }
    @AppStorage("wpm") private var wpm = 300
    @AppStorage("redLetter") private var red = true
    @AppStorage("guides") private var guides = true
    @State private var index = 0

    var body: some View {
        let w = Reading.words(text)
        VStack(alignment: .leading, spacing: 10) {
            if mode == 2 {
                Flow {
                    ForEach(w.indices, id: \.self) { i in
                        Text(w[i]).font(.system(size: size, design: Paper.design))
                            .padding(.horizontal, 3).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 7)
                                .fill(i == index && !done ? AppConfig.accent.opacity(0.28) : Color.clear))
                            .id("w\(i)")
                    }
                }
            } else if done {
                Text(text).font(.system(size: size, design: Paper.design))
            } else {
                HStack {
                    Toggle("Kırmızı harf", isOn: $red)
                    Toggle("Çizgiler", isOn: $guides)
                }.toggleStyle(.button).font(.caption)
                flash(w.indices.contains(index) ? w[index] : "")
                Text("\(wpm) kelime/dk").font(.footnote.italic()).frame(maxWidth: .infinity)
            }
            if !done {
                Button("Metni bitir") { done = true }.font(.caption)
            }
        }
        .task(id: "\(active)|\(wpm)|\(done)") {
            guard active, !done else { return }
            while index < w.count {
                try? await Task.sleep(nanoseconds: UInt64(60.0 / Double(wpm) * 1_000_000_000))
                if Task.isCancelled { return }
                if index + 1 >= w.count { done = true; return }
                index += 1
                if mode == 2 { onWord(index) }
            }
        }
    }

    private func flash(_ word: String) -> some View {
        GeometryReader { g in
            let px = g.size.width * 0.38
            let chars = Array(word)
            let n = chars.count
            let k = n <= 1 ? 0 : (n <= 5 ? 1 : (n <= 9 ? 2 : (n <= 13 ? 3 : 4)))
            let pre = String(chars.prefix(k))
            let mid = n > 0 ? String(chars[k]) : ""
            let post = String(chars.dropFirst(k + 1))
            let base: CGFloat = 36
            let need = max(width(pre + mid, base) / px, width(mid + post, base) / (g.size.width - px))
            let fs = need > 1 ? base / need : base
            let x = px - width(pre, fs) - width(mid, fs) / 2
            ZStack(alignment: .topLeading) {
                if guides {
                    Path { p in
                        for y in [CGFloat(2), 118] {
                            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y))
                        }
                        p.move(to: CGPoint(x: px, y: 2)); p.addLine(to: CGPoint(x: px, y: 24))
                        p.move(to: CGPoint(x: px, y: 96)); p.addLine(to: CGPoint(x: px, y: 118))
                    }.stroke(Color(red: 0.6, green: 0.6, blue: 0.55), lineWidth: 2)
                }
                (Text(pre) + Text(mid).foregroundColor(red ? Color(red: 0.69, green: 0.17, blue: 0.13) : .primary) + Text(post))
                    .font(.system(size: fs, design: Paper.design))
                    .fixedSize()
                    .frame(height: 120)
                    .offset(x: x)
            }
        }
        .frame(height: 120)
    }

    private func width(_ s: String, _ size: CGFloat) -> CGFloat {
        let f = UIFont.systemFont(ofSize: size)
        let serif = f.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? f
        return (s as NSString).size(withAttributes: [.font: serif]).width
    }
}

extension Reading {
    /// Tarama paragrafı soru köküyle birlikte "stem"e yazdıysa ikisini ayırır.
    static func split(_ q: Question) -> Question {
        guard AppConfig.id == "paragraf", q.group == nil, (q.passage ?? "").isEmpty,
              let re = try? NSRegularExpression(pattern: #"[.!?…]["”’)]?\s+|\n+"#) else { return q }
        let s = q.stem.trimmingCharacters(in: .whitespacesAndNewlines)
        let cuts = re.matches(in: s, range: NSRange(s.startIndex..., in: s))
            .compactMap { Range($0.range, in: s)?.upperBound }
        guard let c = cuts.last(where: { words(String(s[$0...])).count >= 4 }) else { return q }
        let head = String(s[..<c]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard words(head).count >= 15 else { return q }
        var r = q
        r.passage = head
        r.stem = String(s[c...])
        return r
    }
}

