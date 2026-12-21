import SwiftUI

struct Question: Codable, Identifiable, Hashable {
    var id: String
    var source: String
    var topic: String
    var group: String? = nil
    var passage: String? = nil
    var stem: String
    var options: [String]
    var answer: Int? = nil
    var test: String? = nil
    var no: Int? = nil
    var hard = false
    var fav = false
    var note = ""
    var figure: String? = nil
}

struct Attempt: Codable, Identifiable {
    var id = UUID()
    var qid: String
    var chosen: Int?
    var correct: Bool
    var secs: Double
    var session: Int
    var topic: String
    var date = Date()
}

struct Review: Codable { var wrong = 0; var streak = 0; var learned = false; var slow = false }

struct DB: Codable {
    var questions: [Question] = []
    var attempts: [Attempt] = []
    var review: [String: Review] = [:]
    var sessionSecs: [Int: Double] = [:]
    var session = 0
    var lastActive: Date? = nil
}

extension AppConfig {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    static var scanTopics: [String] { baseTopics + (hasSozel ? ["Sözel Mantık"] : []) }
    static var topics: [String] { baseTopics + (hasSozel && isPad ? ["Sözel Mantık"] : []) }
}

func stableHash(_ s: String) -> String {
    var h: UInt64 = 1469598103934665603
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
    return String(h, radix: 16)
}

func fmt(_ s: Int) -> String { String(format: "%02d:%02d", s / 60, s % 60) }

final class Store: ObservableObject {
    @Published var db = DB()
    let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("\(AppConfig.id)_db.json")

    init() {
        if let d = try? Data(contentsOf: url), let x = try? JSONDecoder().decode(DB.self, from: d) { db = x }
    }
    func save() {
        if let d = try? JSONEncoder().encode(db) { try? d.write(to: url, options: .atomic) }
    }
    var usable: [Question] {
        db.questions.filter { $0.answer != nil && $0.topic != "Belirsiz" && ($0.topic != "Sözel Mantık" || AppConfig.isPad) }
    }
    func q(_ id: String) -> Question? { db.questions.first { $0.id == id } }
    var due: [Question] {
        let ids = Set(db.review.filter { ($0.value.wrong > 0 && !$0.value.learned) || $0.value.slow }.keys)
        return usable.filter { ids.contains($0.id) }
    }
    func mutate(_ id: String, _ f: (inout Question) -> Void) {
        if let i = db.questions.firstIndex(where: { $0.id == id }) { f(&db.questions[i]); save() }
    }
    func touchSession() {
        let now = Date()
        if db.session == 0 || db.lastActive == nil || now.timeIntervalSince(db.lastActive!) > 600 { db.session += 1 }
        db.lastActive = now
    }
    func tick() {
        db.sessionSecs[db.session, default: 0] += 1
        db.lastActive = Date()
    }
    func record(_ q: Question, chosen: Int?, secs: Double, target: Double) {
        let ok = chosen != nil && chosen == q.answer
        db.attempts.append(Attempt(qid: q.id, chosen: chosen, correct: ok, secs: secs, session: db.session, topic: q.topic))
        var r = db.review[q.id] ?? Review()
        if !ok {
            r.wrong += 1; r.streak = 0; r.learned = false
        } else {
            if r.wrong > 0 && !r.learned { r.streak += 1; if r.streak >= 3 { r.learned = true } }
            r.slow = secs > target
        }
        if (r.wrong > 0 && !r.learned) || r.slow { db.review[q.id] = r } else { db.review[q.id] = nil }
        db.lastActive = Date()
        save()
    }
    func today() -> Int {
        let c = Calendar.current
        return db.attempts.filter { c.isDateInToday($0.date) }.count
    }
    var streak: Int {
        let cal = Calendar.current
        let days = Set(db.attempts.map { cal.startOfDay(for: $0.date) })
        var d = cal.startOfDay(for: Date())
        if !days.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while days.contains(d) { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }
}
