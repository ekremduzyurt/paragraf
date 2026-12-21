import AVFoundation
import SwiftUI

/// Odak sesleri (cihazda üretilir) ve tarama sırasında uygulamayı arka planda açık tutan sessiz ses.
final class AudioHub {
    static let shared = AudioHub()
    static let names = ["Kapalı", "Yağmur", "Derin odak", "Sakin tınılar"]
    private var music: AVAudioPlayer?
    private var silent: AVAudioPlayer?

    private init() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let t = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if t == AVAudioSession.InterruptionType.ended.rawValue { self?.music?.play(); self?.silent?.play() }
        }
    }
    private func activate() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    private func loop(_ d: Data) -> AVAudioPlayer? {
        activate()
        let p = try? AVAudioPlayer(data: d)
        p?.numberOfLoops = -1
        p?.play()
        return p
    }
    func play(_ i: Int) {
        music?.stop(); music = nil
        if i > 0 { music = loop(Self.wav(i)) }
    }
    func keepAlive(_ on: Bool) {
        if on { if silent == nil { silent = loop(Self.wav(0)) } }
        else { silent?.stop(); silent = nil }
    }

    private static func wav(_ kind: Int) -> Data {
        let rate = 22050, secs = 12
        var last = 0.0
        var pcm = Data()
        for i in 0..<(rate * secs) {
            let t = Double(i) / Double(rate)
            var v = 0.0
            switch kind {
            case 1: last = last * 0.55 + Double.random(in: -1...1) * 0.45; v = last * 0.22
            case 2: last = (last + 0.02 * Double.random(in: -1...1)) / 1.02; v = last * 2.2
            case 3:
                // Tam sayı devirli frekanslar: döngü ek yeri duyulmaz.
                for (n, f) in [220.0, 277.25, 329.75, 440.0].enumerated() {
                    v += sin(2 * .pi * f * t) * (0.55 + 0.45 * sin(2 * .pi * t * Double(n + 1) / Double(secs))) * 0.045
                }
            default: v = 0
            }
            var s = Int16(max(-1, min(1, v)) * 32767).littleEndian
            pcm.append(Data(bytes: &s, count: 2))
        }
        var d = Data()
        func str(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func u32(_ x: Int) { var v = UInt32(x).littleEndian; d.append(Data(bytes: &v, count: 4)) }
        func u16(_ x: Int) { var v = UInt16(x).littleEndian; d.append(Data(bytes: &v, count: 2)) }
        str("RIFF"); u32(36 + pcm.count); str("WAVEfmt "); u32(16); u16(1); u16(1)
        u32(rate); u32(rate * 2); u16(2); u16(16); str("data"); u32(pcm.count)
        d.append(pcm)
        return d
    }
}

struct MusicMenu: View {
    @AppStorage("music") private var music = 0
    var body: some View {
        Menu {
            Picker("Odak sesi", selection: $music) {
                ForEach(AudioHub.names.indices, id: \.self) { Text(AudioHub.names[$0]).tag($0) }
            }
        } label: {
            Image(systemName: music == 0 ? "music.note" : "music.note.list").font(.title2)
        }
    }
}

struct FocusSound: ViewModifier {
    @AppStorage("music") private var music = 0
    func body(content: Content) -> some View {
        content
            .onAppear { AudioHub.shared.play(music) }
            .onDisappear { AudioHub.shared.play(0) }
            .onChange(of: music) { AudioHub.shared.play($0) }
    }
}

