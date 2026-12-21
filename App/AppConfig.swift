import SwiftUI

enum AppConfig {
    static let id = "paragraf"
    static let name = "PARAGRAF"
    static let accent = Color(red: 0.851, green: 0.176, blue: 0.227)
    static let dark = Color(red: 0.77, green: 0.12, blue: 0.17)
    static let symbol = "text.alignleft"
    static let baseTopics = ["Ana düşünce", "Yardımcı düşünceler", "Konu ve başlık bulma", "Paragrafta soru", "Akışı bozan cümle", "Paragrafı ikiye bölme", "Boşluk tamamlama", "Cümle sıralama", "Kesin çıkarılan / çıkarılamayan yargı", "Yazarın tutumu ve anlatım özellikleri", "Çoklu paragraf soruları", "Anlatım biçimleri ve düşünceyi geliştirme"]
    static let hasSozel = true
    static let split = true
    static let examName = "KPSS"
    static let subject = "Türkçe paragraf"
    static let stemRule = "- Paragraf sorusunda \"passage\" paragrafın kendisi, \"stem\" soru kökü (örn \"Bu parçanın ana fikri hangisidir?\") olsun. Boşluk doldurma, cümle sıralama ve I-II-III yargılı sorularda tüm metni (yargılar dahil) \"passage\"a, soru cümlesini \"stem\"e yaz.\n- Sözel mantık (ortak bilgi metni ve ona bağlı 3-4 soru) sorularını \"Sözel Mantık\" konusuna ve aynı group değerine ver."
}

