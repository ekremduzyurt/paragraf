import Foundation
import Security

enum Keychain {
    static func set(_ v: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: "gemini_\(AppConfig.id)"]
        SecItemDelete(q as CFDictionary)
        var a = q
        a[kSecValueData as String] = Data(v.utf8)
        SecItemAdd(a as CFDictionary, nil)
    }
    static func get() -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: "gemini_\(AppConfig.id)",
                                kSecReturnData as String: true]
        var r: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data {
            return String(decoding: d, as: UTF8.self)
        }
        return ""
    }
}

struct GeminiError: Error { var msg: String; var rate = false; var code = 0 }

enum Gemini {
    static let base = "https://generativelanguage.googleapis.com/v1beta"

    /// Anahtar yapıştırılınca çağrılır: metin üretebilen Gemini modellerini bulup en uygun sıraya dizer.
    static func models(key: String) async throws -> [String] {
        guard let url = URL(string: "\(base)/models?pageSize=200&key=\(key)") else { throw GeminiError(msg: "Anahtar geçersiz") }
        let (d, resp) = try await URLSession.shared.data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw GeminiError(msg: "Anahtar geçersiz veya erişim yok") }
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        let arr = j?["models"] as? [[String: Any]] ?? []
        let skip = ["tts", "image", "live", "audio", "embedding", "robotics", "computer", "gemma"]
        let names = arr.filter { ($0["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true }
            .compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
            .filter { n in n.hasPrefix("gemini-") && !skip.contains { n.contains($0) } }
        func version(_ n: String) -> Double { Double(n.split(separator: "-").dropFirst().first ?? "") ?? 0 }
        func rank(_ n: String) -> Int { n.contains("lite") ? 2 : (n.contains("flash") ? 0 : 1) }
        return names.sorted { version($0) != version($1) ? version($0) > version($1) : rank($0) < rank($1) }
    }

    static func generate(model: String, key: String, prompt: String, image: Data? = nil) async throws -> String {
        guard let url = URL(string: "\(base)/models/\(model):generateContent?key=\(key)") else { throw GeminiError(msg: "Adres hatası") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 240
        var parts0: [[String: Any]] = [["text": prompt]]
        if let img = image { parts0.append(["inline_data": ["mime_type": "image/jpeg", "data": img.base64EncodedString()]]) }
        let body: [String: Any] = [
            "contents": [["parts": parts0]],
            "generationConfig": ["temperature": 0, "responseMimeType": "application/json"]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (d, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw GeminiError(msg: "Limit doldu", rate: true) }
        guard code == 200 else { throw GeminiError(msg: "Hata \(code)", code: code) }
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        let cand = (j?["candidates"] as? [[String: Any]])?.first
        let parts = (cand?["content"] as? [String: Any])?["parts"] as? [[String: Any]]
        return parts?.first?["text"] as? String ?? ""
    }
}
