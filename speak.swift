#!/usr/bin/swift
// speak — a tiny text-to-speech command line tool and voice picker for macOS.
// https://opensource.org/licenses/MIT  (see LICENSE)
//
// IMPORTANT: run this file with the `swift` interpreter (`swift speak.swift ...`).
// A binary built with swiftc only sees a few legacy voices; the interpreter also sees
// neural voices. See README.md.

import AppKit
import AVFoundation
import NaturalLanguage

let speakVersion = "0.7.4"

// MARK: - Helpers

func normalizeCode(_ s: String) -> String {
    let parts = s.replacingOccurrences(of: "_", with: "-").split(separator: "-").map(String.init)
    guard let lang = parts.first else { return s }
    if parts.count >= 2 { return lang.lowercased() + "-" + parts[1].uppercased() }
    return lang.lowercased()
}

/// Regional variant used when only a bare language ("en") is given.
let preferredRegion: [String: String] = [
    "da": "da-DK", "de": "de-DE", "en": "en-US", "es": "es-ES", "fi": "fi-FI", "fr": "fr-FR", "it": "it-IT",
    "ja": "ja-JP", "ko": "ko-KR", "nb": "nb-NO", "nl": "nl-NL", "pl": "pl-PL", "pt": "pt-BR", "ru": "ru-RU",
    "sv": "sv-SE", "tr": "tr-TR", "uk": "uk-UA", "zh": "zh-CN",
]

let samplePhrases: [String: String] = [
    "de": "Fertig! Was kommt als Nächstes?",
    "en": "Done! What's next?",
    "es": "¡Listo! ¿Qué sigue?",
    "fr": "C'est fait ! Et ensuite ?",
    "it": "Fatto! E adesso?",
    "ja": "できた！次は？",
    "ko": "끝났어요! 다음은요?",
    "nl": "Klaar! Wat nu?",
    "pl": "Gotowe! Co dalej?",
    "pt": "Pronto! E agora?",
    "ru": "Готово! Что дальше?",
    "sv": "Klart! Vad blir nästa?",
    "tr": "Tamam! Sırada ne var?",
    "uk": "Готово! Що далі?",
    "zh": "好了！接下来呢？",
]

/// "Everything is lost!" in every language macOS can speak or lists for Read & Speak.
/// Keys: full locale where regions differ, else the base language. Unknown -> English.
let lostPhrases: [String: String] = [
    "ar": "ضاع كل شيء!", "as": "সকলো শেষ!", "bg": "Всичко пропадна!", "bn": "সব শেষ!", "ca": "Tot està perdut!",
    "cs": "Všechno je ztraceno!", "da": "Alt er tabt!", "de": "Alles ist verloren!", "el": "Όλα χάθηκαν!",
    "en": "Everything is lost!", "es": "¡Todo está perdido!", "eu": "Dena galdu da!", "fa": "همه چیز از دست رفت!",
    "fi": "Kaikki on menetetty!", "fr": "Tout est perdu !", "gl": "Todo está perdido!", "gu": "બધું ખતમ થઈ ગયું!",
    "he": "הכול אבוד!", "hi": "सब बर्बाद हो गया!", "hr": "Sve je propalo!", "hu": "Minden elveszett!",
    "id": "Semuanya hancur!", "it": "È tutto perduto!", "ja": "もうおしまいだ！", "kk": "Бәрі бітті!",
    "kn": "ಎಲ್ಲವೂ ಹಾಳಾಯಿತು!", "ko": "다 망했어!", "lt": "Viskas prarasta!", "ml": "എല്ലാം പോയി!", "mr": "सगळं संपलं!",
    "ms": "Habislah semuanya!", "nb": "Alt er tapt!", "ne": "सबै सकियो!", "nl": "Alles is verloren!",
    "no": "Alt er tapt!", "or": "ସବୁ ଶେଷ!", "pa": "ਸਭ ਕੁਝ ਬਰਬਾਦ ਹੋ ਗਿਆ!", "pl": "Wszystko przepadło!",
    "pt": "Está tudo perdido!", "ro": "Totul e pierdut!", "ru": "Всё пропало!", "sk": "Všetko je stratené!",
    "sl": "Vse je izgubljeno!", "sq": "Gjithçka humbi!", "sv": "Allt är förlorat!", "ta": "எல்லாம் போச்சு!",
    "te": "అంతా పోయింది!", "th": "ทุกอย่างพังหมดแล้ว!", "tr": "Her şey mahvoldu!", "uk": "Усе пропало!",
    "ur": "سب برباد ہو گیا!", "vi": "Hỏng hết rồi!", "yue": "玩完喇！", "zh": "全完了！", "zh-HK": "玩完喇！",
]

func lostPhrase(for code: String) -> String {
    let c = normalizeCode(code)
    return lostPhrases[c] ?? lostPhrases[langPrefix(c)] ?? lostPhrases["en"]!
}

/// Auto mode test text: one language -> its phrase alone; two or more -> "Oops! " + the phrase of the first
/// non-English one (or of the second language if somehow all are English).
func autoSampleText(_ cands: [AutoCand]) -> String {
    guard let first = cands.first else { return lostPhrase(for: "en") }
    if cands.count == 1 { return lostPhrase(for: first.voice.language) }
    let other = cands.first(where: { $0.lang != "en" }) ?? cands[1]
    return "Oops! " + lostPhrase(for: other.voice.language)
}

func samplePhrase(for code: String) -> String {
    let lang = String(normalizeCode(code).split(separator: "-").first ?? "en")
    if let s = samplePhrases[lang] { return s }
    // generic: the language's own name, spoken in that language
    return Locale(identifier: lang).localizedString(forLanguageCode: lang) ?? "Hello"
}

/// Region a bare code means: the saved "regions" choice, else the built-in preference.
func regionFor(base: String) -> String? {
    Config.loadRegions()[base] ?? preferredRegion[base]
}

/// 0 neural, 1 gryphon, 2 enhanced / premium, 3 other, 4 mechanical (compact, Eloquence, legacy)
func voiceRank(id: String, quality: Int) -> Int {
    let l = id.lowercased()
    if l.contains("natural") || l.contains("neural") { return 0 }
    if l.contains("gryphon") { return 1 }
    if quality >= 2 { return 2 }
    if l.contains("compact") || l.contains("eloquence") || l.contains("speech.synthesis.voice") { return 4 }
    return 3
}

/// The system's voice for a locale (a bare code means its region, see regionFor). If macOS picks a
/// mechanical voice (compact, Eloquence, ...) while a better one is installed for the locale, use the better one.
func systemVoice(for rawCode: String) -> AVSpeechSynthesisVoice? {
    let code = normalizeCode(rawCode)
    let base = String(code.split(separator: "-").first ?? "")
    let target = code.contains("-") ? code : (regionFor(base: code) ?? code)
    let sameLocale = AVSpeechSynthesisVoice.speechVoices().filter { normalizeCode($0.language) == target }
    var v = AVSpeechSynthesisVoice(language: target)
    if let cur = v, normalizeCode(cur.language) != target, !sameLocale.isEmpty { v = nil }
    // AVSpeechSynthesisVoice(language: "bn") returns an English (en-IN) voice: never use another language's voice
    if let cur = v, case let vb = langPrefix(cur.language), vb != base, ![["nb", "no"], ["he", "iw"], ["id", "in"]].contains(Set([vb, base])) { v = nil }
    if v == nil || voiceRank(id: v!.identifier, quality: v!.quality.rawValue) == 4,
       let best = sameLocale.min(by: { (voiceRank(id: $0.identifier, quality: $0.quality.rawValue), $0.name)
                                     < (voiceRank(id: $1.identifier, quality: $1.quality.rawValue), $1.name) }),
       v == nil || voiceRank(id: best.identifier, quality: best.quality.rawValue) < 4 {
        v = best
    }
    return v ?? AVSpeechSynthesisVoice.speechVoices().first { normalizeCode($0.language).hasPrefix(base + "-") }
}

func shellQuote(_ s: String) -> String {
    if s.range(of: "^[A-Za-z0-9._@%+=:,/-]+$", options: .regularExpression) != nil { return s }
    if !s.contains("'") { return "'" + s + "'" }
    if !s.contains("!") {
        var e = ""
        for ch in s {
            if "\\\"$`".contains(ch) { e.append("\\") }
            e.append(ch)
        }
        return "\"" + e + "\""
    }
    // contains both ' and ! : ANSI-C quoting works in bash and zsh regardless of history expansion
    let e = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    return "$'" + e + "'"
}

// MARK: - Config (~/.config/speak/defaults.json)
//
// {
//   "ru-RU": "com.apple.ttsbundle.gryphon-neural_Yelena_ru-RU_premium",   <- default voice per language
//   "en-US": "com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium",
//   "auto":  ["com.apple.ttsbundle.gryphon-neural_Yelena_ru-RU_premium", "com.apple.ttsbundle.gryphon-neural_Sakura_ja-JP_premium"]
// }

enum Config {
    static var path: String {
        ProcessInfo.processInfo.environment["SPEAK_CONFIG"] ?? NSHomeDirectory() + "/.config/speak/defaults.json"
    }

    static func raw() -> [String: Any] {
        guard let d = FileManager.default.contents(atPath: path),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    /// language code -> voice identifier
    static func load() -> [String: String] {
        var m: [String: String] = [:]
        for (k, v) in raw() { if let s = v as? String { m[k] = s } }
        return m
    }

    /// voice identifiers that take part in auto mode
    static func loadAuto() -> [String] {
        (raw()["auto"] as? [Any])?.compactMap { $0 as? String } ?? []
    }

    /// window settings, e.g. {"country": "US", "hideMechanic": "1"}
    static func loadUI() -> [String: String] {
        (raw()["ui"] as? [String: Any])?.compactMapValues { $0 as? String } ?? [:]
    }

    /// bare language -> region it means, e.g. {"en": "en-GB"}
    static func loadRegions() -> [String: String] {
        var m: [String: String] = [:]
        for (k, v) in (raw()["regions"] as? [String: Any]) ?? [:] {
            if let r = v as? String { m[normalizeCode(k)] = normalizeCode(r) }
        }
        return m
    }

    /// ui / regions == nil keep the saved values
    static func save(defaults: [String: String], auto: [String], ui: [String: String]? = nil, regions: [String: String]? = nil) {
        var o: [String: Any] = defaults
        if !auto.isEmpty { o["auto"] = auto }
        let u = ui ?? loadUI()
        if !u.isEmpty { o["ui"] = u }
        let r = regions ?? loadRegions()
        if !r.isEmpty { o["regions"] = r }
        if let vs = raw()["voiceSettings"] as? [String: Any], !vs.isEmpty { o["voiceSettings"] = vs }
        write(o)
    }

    static func write(_ o: [String: Any]) {
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            try? d.write(to: url, options: .atomic)
        }
    }

    /// changes one window setting on disk ("ui" key), keeping the rest of the file and the other ui keys as they
    /// are there, so a second open window with older values does not undo it
    static func setUI(_ key: String, _ value: String?) {
        var o = raw()
        var u = loadUI()
        u[key] = value
        o["ui"] = u.isEmpty ? nil : u
        write(o)
    }

    /// voice identifier -> its speech settings ("voiceSettings" key)
    static func loadVoiceSettings() -> [String: VoiceSettings] {
        var m: [String: VoiceSettings] = [:]
        for (k, v) in (raw()["voiceSettings"] as? [String: Any]) ?? [:] {
            if let d = v as? [String: Any] { let st = VoiceSettings(d); if !st.isEmpty { m[k] = st } }
        }
        return m
    }

    /// replaces only the "voiceSettings" key, everything else in the file is kept as is
    static func saveVoiceSettings(_ m: [String: VoiceSettings]) {
        var o = raw()
        let d = m.filter { !$0.value.isEmpty }.mapValues { $0.dict }
        if d.isEmpty { o["voiceSettings"] = nil } else { o["voiceSettings"] = d }
        write(o)
    }

    /// Saved default.
    /// ru-RU: "ru-RU", then "ru".
    /// ru (bare): "ru" (old style); if "regions" names a region for ru: that region's default only
    /// (else the system voice of that region); otherwise the saved ru-* defaults (built-in preferred
    /// region first, then alphabetical).
    static func defaultVoice(for rawCode: String) -> AVSpeechSynthesisVoice? {
        let code = normalizeCode(rawCode)
        let m = load()
        var keys = [code]
        if code.contains("-") {
            keys.append(String(code.split(separator: "-")[0]))
        } else {
            if let r = loadRegions()[code] {
                // an explicit choice wins: its default, else (in resolveVoice) the system voice of that region
                keys.append(r)
                for k in keys { if let id = m[k], let v = AVSpeechSynthesisVoice(identifier: id) { return v } }
                return nil
            }
            let pref = preferredRegion[code]
            keys += m.keys.filter { $0.hasPrefix(code + "-") && !keys.contains($0) }.sorted { a, b in
                if (a == pref) != (b == pref) { return a == pref }
                return a < b
            }
        }
        for k in keys {
            if let id = m[k], let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        }
        return nil
    }
}

// MARK: - Per-voice speech settings

/// Per-voice speech settings; nil = the system default. Saved as "voiceSettings": {"<voice id>": {...}}.
/// Measured on macOS 27 (see speak_lab): neural voices ignore pitchMultiplier; turning sentence ends into
/// commas ("smooth pauses") removed the audible breaths of a neural English voice;
/// prefersAssistiveTechnologySettings makes macOS use the Spoken Content voice and rate instead.
struct VoiceSettings: Equatable {
    var rate: Float? = nil           // 0...1, default 0.5
    var pitch: Float? = nil          // 0.5...2, default 1
    var volume: Float? = nil         // 0...1, default 1
    var preDelay: Double? = nil      // seconds of silence before
    var postDelay: Double? = nil     // seconds of silence after
    var smoothPauses: Bool? = nil    // sentence ends -> commas
    var systemSettings: Bool? = nil  // prefersAssistiveTechnologySettings

    init() {}
    /// unknown keys (e.g. the removed "muteBreaths" of older configs) are ignored
    init(_ d: [String: Any]) {
        func n(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        func b(_ k: String) -> Bool? { (d[k] as? NSNumber)?.boolValue }
        rate = n("rate").map { Float(min(1, max(0, $0))) }
        pitch = n("pitch").map { Float(min(2, max(0.5, $0))) }
        volume = n("volume").map { Float(min(1, max(0, $0))) }
        preDelay = n("preDelay").map { max(0, $0) }
        postDelay = n("postDelay").map { max(0, $0) }
        smoothPauses = b("smoothPauses").flatMap { $0 ? true : nil }
        systemSettings = b("systemSettings").flatMap { $0 ? true : nil }
    }
    var isEmpty: Bool { self == VoiceSettings() }
    var dict: [String: Any] {
        func r(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        var d: [String: Any] = [:]
        if let v = rate { d["rate"] = r(Double(v)) }
        if let v = pitch { d["pitch"] = r(Double(v)) }
        if let v = volume { d["volume"] = r(Double(v)) }
        if let v = preDelay { d["preDelay"] = r(v) }
        if let v = postDelay { d["postDelay"] = r(v) }
        if smoothPauses == true { d["smoothPauses"] = true }
        if systemSettings == true { d["systemSettings"] = true }
        return d
    }
    /// values set in `o` win
    func merged(_ o: VoiceSettings) -> VoiceSettings {
        var m = self
        if let v = o.rate { m.rate = v }; if let v = o.pitch { m.pitch = v }; if let v = o.volume { m.volume = v }
        if let v = o.preDelay { m.preDelay = v }; if let v = o.postDelay { m.postDelay = v }
        if let v = o.smoothPauses { m.smoothPauses = v }; if let v = o.systemSettings { m.systemSettings = v }
        return m
    }
    var summary: String {
        var t: [String] = []
        if let v = rate { t.append(String(format: "rate %.2f", v)) }
        if let v = pitch { t.append(String(format: "pitch %.2f", v)) }
        if let v = volume { t.append(String(format: "volume %.2f", v)) }
        if let v = preDelay { t.append(String(format: "pause before %.2fs", v)) }
        if let v = postDelay { t.append(String(format: "pause after %.2fs", v)) }
        if smoothPauses == true { t.append("smooth pauses") }
        if systemSettings == true { t.append("system Spoken Content settings") }
        return t.joined(separator: ", ")
    }
    func text(_ t: String) -> String { smoothPauses == true ? smoothText(t) : t }
    func apply(_ u: AVSpeechUtterance) {
        if let v = rate { u.rate = v }
        if let v = pitch { u.pitchMultiplier = v }
        if let v = volume { u.volume = v }
        if let v = preDelay { u.preUtteranceDelay = v }
        if let v = postDelay { u.postUtteranceDelay = v }
        if systemSettings == true { u.prefersAssistiveTechnologySettings = true }
    }
}

/// "Job's done! I finished. Waiting." -> "Job's done, I finished, Waiting": no sentence breaks, so neural
/// voices take no breath between sentences (questions / exclamations lose their intonation).
func smoothText(_ t: String) -> String {
    t.replacingOccurrences(of: "[.!?…]+(\\s+)", with: ",$1", options: .regularExpression)
     .replacingOccurrences(of: "[.!?…]+\\s*$", with: "", options: .regularExpression)
}

/// set by --rate / --pitch / --volume / --smooth; win over the saved per-voice settings
var cliOverride = VoiceSettings()
/// --raw: ignore the saved per-voice settings
var ignoreSavedSettings = false

func settingsFor(_ id: String?) -> VoiceSettings {
    let saved = (ignoreSavedSettings || id == nil) ? VoiceSettings() : (Config.loadVoiceSettings()[id!] ?? VoiceSettings())
    return saved.merged(cliOverride)
}

func makeUtterance(_ text: String, voice: AVSpeechSynthesisVoice?, settings st: VoiceSettings? = nil) -> AVSpeechUtterance {
    let s = st ?? settingsFor(voice?.identifier)
    let u = AVSpeechUtterance(string: s.text(text))
    u.voice = voice
    s.apply(u)
    return u
}

// MARK: - --output: render with write() into one buffer, then write it to a file

/// all rendered audio is converted to this (one format, so parts of different voices can be queued)
let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false)!

/// mono float samples of one buffer the synthesizer hands to write() (Float32 / Int16 / Int32, any layout)
func monoSamples(_ b: AVAudioPCMBuffer) -> [Float] {
    let n = Int(b.frameLength), ch = Int(b.format.channelCount), il = b.format.isInterleaved
    guard n > 0, ch > 0 else { return [] }
    func read<T>(_ p: UnsafePointer<UnsafeMutablePointer<T>>, _ conv: (T) -> Float) -> [Float] {
        (0..<n).map { k in il ? conv(p[0][k * ch]) : conv(p[0][k]) }
    }
    if let p = b.floatChannelData { return read(p) { $0 } }
    if let p = b.int16ChannelData { return read(p) { Float($0) / 32768 } }
    if let p = b.int32ChannelData { return read(p) { Float($0) / 2147483648 } }
    return []
}

/// samples at `rate` -> a pcmFormat buffer (resampled once, for the whole utterance)
func makePCM(_ x: [Float], rate: Double) -> AVAudioPCMBuffer? {
    guard !x.isEmpty, let srcFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
          let src = AVAudioPCMBuffer(pcmFormat: srcFmt, frameCapacity: AVAudioFrameCount(x.count)) else { return nil }
    x.withUnsafeBufferPointer { src.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
    src.frameLength = AVAudioFrameCount(x.count)
    if rate == pcmFormat.sampleRate { return src }
    guard let conv = AVAudioConverter(from: srcFmt, to: pcmFormat),
          let out = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(Double(x.count) * pcmFormat.sampleRate / rate) + 4096)
    else { return nil }
    var fed = false
    var e: NSError?
    let st = conv.convert(to: out, error: &e) { _, status in
        if fed { status.pointee = .endOfStream; return nil }
        fed = true; status.pointee = .haveData; return src
    }
    return st == .error || out.frameLength == 0 ? nil : out
}

/// pre / post silence (seconds) around a buffer
func withDelays(_ b: AVAudioPCMBuffer, pre: Double, post: Double) -> AVAudioPCMBuffer {
    let sr = b.format.sampleRate, a = Int(pre * sr), z = Int(post * sr), n = Int(b.frameLength)
    if a <= 0 && z <= 0 { return b }
    guard let o = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(a + n + z)) else { return b }
    let d = o.floatChannelData![0]
    d.initialize(repeating: 0, count: a + n + z)
    (d + a).update(from: b.floatChannelData![0], count: n)
    o.frameLength = AVAudioFrameCount(a + n + z)
    return o
}

func concatPCM(_ bs: [AVAudioPCMBuffer]) -> AVAudioPCMBuffer? {
    let total = bs.reduce(0) { $0 + Int($1.frameLength) }
    guard total > 0, let o = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(total)) else { return nil }
    var at = 0
    for b in bs { (o.floatChannelData![0] + at).update(from: b.floatChannelData![0], count: Int(b.frameLength)); at += Int(b.frameLength) }
    o.frameLength = AVAudioFrameCount(total)
    return o
}

/// Renders an utterance to one pcmFormat buffer with AVSpeechSynthesizer.write; nil when it fails / times out.
final class Renderer {
    let synth = AVSpeechSynthesizer()
    func render(_ u: AVSpeechUtterance, timeout: Double, done: @escaping (AVAudioPCMBuffer?) -> Void) {
        var samples: [Float] = []
        var rate = 0.0
        var finished = false
        func finish(_ ok: Bool) {
            guard !finished else { return }
            finished = true
            done(ok ? makePCM(samples, rate: rate) : nil)
        }
        synth.write(u) { buf in
            guard let p = buf as? AVAudioPCMBuffer else { return }
            if p.frameLength == 0 { DispatchQueue.main.async { finish(true) }; return }
            rate = p.format.sampleRate
            samples += monoSamples(p)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(false) }
    }
    func stop() { synth.stopSpeaking(at: .immediate) }
}

typealias SpeakItem = (text: String, voice: AVSpeechSynthesisVoice?, settings: VoiceSettings)

/// renders the items one after another (adding their pauses) -> buffers, or nil
func renderItems(_ items: [SpeakItem], renderer: Renderer,
                 done: @escaping ([AVAudioPCMBuffer]?) -> Void) {
    var out: [AVAudioPCMBuffer] = []
    func step(_ i: Int) {
        guard i < items.count else { done(out); return }
        let it = items[i]
        let u = makeUtterance(it.text, voice: it.voice, settings: it.settings)
        u.preUtteranceDelay = 0; u.postUtteranceDelay = 0   // added as silence below
        renderer.render(u, timeout: 15 + Double(it.text.count) * 0.2) { b in
            guard let b = b else { done(nil); return }
            out.append(withDelays(b, pre: it.settings.preDelay ?? 0, post: it.settings.postDelay ?? 0))
            step(i + 1)
        }
    }
    step(0)
}

/// -d / --debug and -o / --output, set by runCLI
var debugMode = false
var outputPath: String? = nil

func resolveVoice(code rawCode: String) -> AVSpeechSynthesisVoice? {
    let code = normalizeCode(rawCode)
    return Config.defaultVoice(for: code) ?? systemVoice(for: code)
}

func langPrefix(_ code: String) -> String {
    String(normalizeCode(code).split(separator: "-").first ?? "")
}

// MARK: - Auto mode (mixed-language text)

struct AutoCand {
    let lang: String          // language prefix: "ru", "en", ...
    let voice: AVSpeechSynthesisVoice
}

struct Segment {
    var lang: String
    var voice: AVSpeechSynthesisVoice
    var text: String
}

/// Languages of auto mode when no auto voices are saved: SPEAK_LANGS if set; otherwise the macOS preferred
/// languages (System Settings › General › Language & Region), reduced to base codes, deduplicated, in order,
/// keeping only those with an installed voice, at most the first two; "ru,en" only when that leaves nothing.
/// SPEAK_LANGS is used as given (no limit).
func fallbackLangCodes(env: String? = ProcessInfo.processInfo.environment["SPEAK_LANGS"],
                       preferred: [String] = Locale.preferredLanguages,
                       hasVoice: (String) -> Bool = { resolveVoice(code: $0) != nil }) -> [String] {
    if let e = env?.trimmingCharacters(in: .whitespaces), !e.isEmpty {
        return e.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var seen = Set<String>(), out: [String] = []
    for p in preferred {
        let l = langPrefix(p.replacingOccurrences(of: "_", with: "-"))
        if !l.isEmpty, seen.insert(l).inserted, hasVoice(l) { out.append(l) }
    }
    return out.isEmpty ? ["ru", "en"] : Array(out.prefix(2))   // the first two system languages
}

/// Voices taking part in auto mode: the "auto" list from the config (one per language);
/// when empty, the per-language defaults of fallbackLangCodes() (SPEAK_LANGS, else the system languages).
func autoCandidates(ids: [String]? = nil) -> [AutoCand] {
    var out: [AutoCand] = []
    var seen = Set<String>()
    for id in ids ?? Config.loadAuto() {
        guard let v = AVSpeechSynthesisVoice(identifier: id) else { continue }
        let l = langPrefix(v.language)
        if seen.insert(l).inserted { out.append(AutoCand(lang: l, voice: v)) }
    }
    if out.isEmpty {
        for c in fallbackLangCodes() {
            let l = langPrefix(c)
            if let v = resolveVoice(code: c), seen.insert(l).inserted { out.append(AutoCand(lang: l, voice: v)) }
        }
    }
    return out
}

/// Writing system of a letter; nil for digits, punctuation, spaces and combining marks.
func scriptOf(_ u: Unicode.Scalar) -> String? {
    let v = u.value
    switch v {
    case 0x0400...0x052F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F: return "cyr"
    case 0x0370...0x03FF, 0x1F00...0x1FFF: return "grk"
    case 0x0590...0x05FF: return "heb"
    case 0x0600...0x06FF, 0x0750...0x077F: return "ara"
    case 0x0900...0x097F: return "hi"          // Devanagari (hi, mr, ne)
    case 0x0980...0x09FF: return "beng"        // Bengali / Assamese
    case 0x0A00...0x0A7F: return "guru"
    case 0x0A80...0x0AFF: return "gujr"
    case 0x0B00...0x0B7F: return "orya"
    case 0x0B80...0x0BFF: return "taml"
    case 0x0C00...0x0C7F: return "telu"
    case 0x0C80...0x0CFF: return "knda"
    case 0x0D00...0x0D7F: return "mlym"
    case 0x0E00...0x0E7F: return "th"
    case 0x3040...0x30FF: return "kana"
    case 0xAC00...0xD7AF, 0x1100...0x11FF: return "hangul"
    case 0x3400...0x4DBF, 0x4E00...0x9FFF: return "han"
    default:
        guard u.properties.isAlphabetic else { return nil }
        return "lat"
    }
}

func scriptsFor(lang: String) -> Set<String> {
    switch lang {
    case "ru", "uk", "bg", "be", "sr", "mk", "kk": return ["cyr"]
    case "el": return ["grk"]
    case "ar", "fa", "ur": return ["ara"]
    case "he": return ["heb"]
    case "hi", "mr", "ne": return ["hi"]
    case "bn", "as": return ["beng"]
    case "pa": return ["guru"]
    case "gu": return ["gujr"]
    case "or": return ["orya"]
    case "ta": return ["taml"]
    case "te": return ["telu"]
    case "kn": return ["knda"]
    case "ml": return ["mlym"]
    case "th": return ["th"]
    case "ja": return ["kana", "han"]
    case "ko": return ["hangul", "han"]
    case "zh", "yue": return ["han"]
    default: return ["lat"]
    }
}

func detect(_ text: String, among cs: [AutoCand]) -> AutoCand {
    let r = NLLanguageRecognizer()
    r.languageConstraints = cs.map { NLLanguage(rawValue: $0.lang) }
    r.processString(text)
    if let raw = r.dominantLanguage?.rawValue {
        let l = String(raw.split(separator: "-")[0])
        if let c = cs.first(where: { $0.lang == l }) { return c }
    }
    return cs[0]
}

/// Split text into per-language segments: first by writing system at word granularity
/// (punctuation, digits and spaces stick to the preceding word), then pick the language of each run
/// among the auto candidates that use that script, then merge neighbours with the same language.
func autoSegments(_ text: String, cands: [AutoCand]) -> [Segment] {
    guard !cands.isEmpty else { return [] }
    struct Run { var script: String?; var text: String }
    var runs: [Run] = []
    for u in text.unicodeScalars {
        let s = scriptOf(u)
        if runs.isEmpty { runs.append(Run(script: s, text: String(u))); continue }
        let last = runs.count - 1
        if s == nil || runs[last].script == s {
            runs[last].text.unicodeScalars.append(u)
        } else if runs[last].script == nil {
            runs[last].script = s
            runs[last].text.unicodeScalars.append(u)
        } else {
            runs.append(Run(script: s, text: String(u)))
        }
    }
    if runs.allSatisfy({ $0.script == nil }) {
        return [Segment(lang: cands[0].lang, voice: cands[0].voice, text: text)]
    }

    var docCache: [String: AutoCand] = [:]
    func pick(_ run: Run) -> AutoCand? {
        guard let sc = run.script else { return nil }
        let cs = cands.filter { scriptsFor(lang: $0.lang).contains(sc) }
        if cs.isEmpty { return nil }
        if cs.count == 1 { return cs[0] }
        // several languages share this script: trust the run itself only when it is long enough,
        // otherwise use the language of all the text in this script
        let words = run.text.split(whereSeparator: { !$0.isLetter }).count
        if words >= 4 { return detect(run.text, among: cs) }
        if let c = docCache[sc] { return c }
        let all = runs.filter { $0.script == sc }.map { $0.text }.joined(separator: " ")
        let c = detect(all, among: cs)
        docCache[sc] = c
        return c
    }

    var picked: [AutoCand?] = runs.map(pick)
    // runs in a script nobody speaks: borrow the neighbour's voice
    for i in picked.indices where picked[i] == nil {
        picked[i] = (stride(from: i - 1, through: 0, by: -1).compactMap { picked[$0] }.first)
            ?? (picked[(i + 1)...].compactMap { $0 }.first) ?? cands[0]
    }
    var out: [Segment] = []
    for (i, run) in runs.enumerated() {
        let c = picked[i]!
        if let last = out.last, last.lang == c.lang {
            out[out.count - 1].text += run.text
        } else {
            out.append(Segment(lang: c.lang, voice: c.voice, text: run.text))
        }
    }
    return out
}

// MARK: - CLI

func usage() -> String {
    """
    speak \(speakVersion) — text to speech with macOS system voices (including neural ones)

    USAGE
      speak                          open the voice picker window (only when stdin is a terminal)
      speak "text"                   AUTO mode: split the text by language, speak each part with its voice
      speak <lang> "text"            language code (ru, ru-RU, en, en-GB, ...): its default voice, no switching
      speak <voice-id> "text"        a specific voice, e.g. com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium, no switching
      speak <lang|voice-id>          say a short sample phrase
      speak [<lang|voice-id>] -f FILE   read the text from a file (also --file FILE)
      ... | speak [<lang|voice-id>]  read the text from standard input
      speak -- "text"                everything after -- is text (e.g. a text that looks like a language code)
      speak list [prefix]            list installed voices (optionally only languages starting with prefix)
      speak help                     this help

    OPTIONS
      -n, --dry-run                  show the segments (language -> voice: text) and do not speak
      -d, --debug                    show the segments on stderr while speaking
      -f, --file FILE                read the text from FILE
      --rate R                       speech rate 0...1 (default 0.5)          these override the voice's saved
      --pitch P                      pitch 0.5...2 (ignored by neural voices)   settings (⚙ in the window)
      --volume V                     volume 0...1
      --smooth / --no-smooth         sentence ends -> commas: no breaths between sentences on neural voices
      --raw                          ignore the saved per-voice settings
      -o, --output FILE              write the speech to an audio file instead of playing: .caf / .wav / .aiff
                                     (48 kHz 32-bit float) or .m4a (AAC)

    TEXT SOURCES (first match wins): -f/--file, command-line words, standard input (when it is a pipe/file).

    AUTO MODE (no language / voice given)
      The text is cut into runs by writing system (Cyrillic, Latin, ...), each run gets the language
      among the "auto" voices that uses that script, neighbours with the same language are merged and
      all parts are spoken one after another: "Он сказал Hello" -> ru voice + en voice.
      The auto voices (one per language) are chosen in the picker window, "Auto mode" entry; if none are
      chosen, the default voices of SPEAK_LANGS are used, else of the macOS preferred languages
      (System Settings › General › Language & Region) that have a voice (the first two), else of ru,en.
      The window's test field starts with "Oops! " + "Everything is lost!" in the first non-English
      auto language (one auto language: just its phrase).

    CONFIG  \(Config.path)
      {"ru-RU": "<voice id>", "en-US": "<voice id>", "en-GB": "<voice id>",
       "regions": {"en": "en-GB"}, "auto": ["<voice id>", "<voice id>"],
       "voiceSettings": {"<voice id>": {"rate": 0.55, "volume": 0.8, "smoothPauses": true}}}
      language code -> default voice; "regions": which region a short code means;
      "auto": the auto-mode voices; "voiceSettings": per-voice rate, pitch, volume, preDelay,
      postDelay (seconds), smoothPauses, systemSettings (⚙ on a voice row; used everywhere the voice
      speaks). Language codes are case-insensitive (EN, en-gb).
      speak en-GB "...": the en-GB default, then the system's en-GB voice.
      speak en "...":    an "en" key; if regions.en is set: the default of that region, else its system
                         voice; without regions.en: the saved en-* defaults (en-US first, then
                         alphabetical), then the system voice of en-US.
      A system voice that is mechanical (compact, Eloquence) is replaced by the best installed one.

    ENVIRONMENT
      SPEAK_LANGS=ru,en,sv   languages of auto mode when no auto voices are saved
                             (default: the macOS preferred languages; ru,en if none has a voice)
      SPEAK_CONFIG=PATH      alternative config file

    EXAMPLES
      speak "Терминът synthesis означава..."          echo "good morning" | speak en-GB
      cat note.txt | speak ru          speak com.apple.voice.enhanced.en-US.Allison -f note.txt
    """
}

/// Looks like a voice identifier or a language code: ru, EN, en-GB, en-gb, en_GB, ar-001.
/// Capitalised words ("Hi", "Ok") never count; all-caps words count only if such a language is installed.
func isVoiceArg(_ s: String) -> Bool {
    if s.contains(".") && !s.contains(" ") { return true }
    guard s.range(of: "^[A-Za-z]{2,3}([-_]([A-Za-z]{2}|[0-9]{3}))?$", options: .regularExpression) != nil else { return false }
    let base = String(s.prefix { $0 != "-" && $0 != "_" })
    return base == base.lowercased() || base == base.uppercased()
}

/// a language code with an installed voice (exact locale for ru-RU, any region for ru)
func isInstalledLang(_ s: String) -> Bool {
    let c = normalizeCode(s)
    let langs = Set(AVSpeechSynthesisVoice.speechVoices().map { normalizeCode($0.language) })
    return c.contains("-") ? langs.contains(c) : langs.contains { $0 == c || $0.hasPrefix(c + "-") }
}

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

func err(_ msg: String) {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
}

func readStdin() -> String {
    let d = FileHandle.standardInput.readDataToEndOfFile()
    return String(decoding: d, as: UTF8.self)
}

/// Counts finished utterances so a queue of several can be awaited.
class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var finished = 0
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { finished += 1 }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { finished += 1 }
}

/// Enqueue all parts on one synthesizer (one continuous stream) and wait for the last one.
func speakAndWait(_ parts: [(text: String, voice: AVSpeechSynthesisVoice?)]) {
    let items: [SpeakItem] = parts.map { ($0.text, $0.voice, settingsFor($0.voice?.identifier)) }
    if let out = outputPath {
        let t0 = Date()
        var result: [AVAudioPCMBuffer]? = nil
        var finished = false
        let renderer = Renderer()
        renderItems(items, renderer: renderer) { result = $0; finished = true }
        while !finished { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        if let bufs = result, let all = concatPCM(bufs) {
            let audio = Double(all.frameLength) / pcmFormat.sampleRate
            if debugMode { err(String(format: "rendered %.2f s of audio in %.0f ms", audio, Date().timeIntervalSince(t0) * 1000)) }
            do {
                let url = URL(fileURLWithPath: (out as NSString).expandingTildeInPath)
                try? FileManager.default.removeItem(at: url)
                let ext = url.pathExtension.lowercased()
                // .m4a / .aac: AAC; everything else (caf, wav, aif, aiff) uncompressed 32-bit float
                let fileSettings: [String: Any] = ["m4a", "aac", "mp4"].contains(ext)
                    ? [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000]
                    : pcmFormat.settings
                do { let f = try AVAudioFile(forWriting: url, settings: fileSettings, commonFormat: .pcmFormatFloat32, interleaved: false)
                     try f.write(from: all) } catch { fail("speak: cannot write \(out): \(error.localizedDescription)") }
                return
            }
        }
        fail("speak: could not render the speech to a file")
    }
    let synth = AVSpeechSynthesizer()
    let d = SpeechDelegate()
    synth.delegate = d
    for p in parts { synth.speak(makeUtterance(p.text, voice: p.voice)) }
    // Wait for the end of speech; the cap only protects against a voice that never reports back.
    let chars = parts.reduce(0) { $0 + $1.text.count }
    let cap = Date().addingTimeInterval(120 + Double(chars) * 0.25)
    while d.finished < parts.count && Date() < cap { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
}

func describe(_ s: Segment) -> String {
    let t = s.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: "⏎")
    return "\(s.lang) -> \(s.voice.name) [\(s.voice.identifier)]: \"\(t)\""
}

func runCLI(_ args: [String]) {
    if let f = args.first {
        switch f {
        case "help", "-h", "--help": print(usage()); exit(0)
        case "version", "--version": print("speak \(speakVersion)"); exit(0)
        case "list":
            let filter = args.count > 1 ? args[1] : ""
            for v in AVSpeechSynthesisVoice.speechVoices() where filter.isEmpty || v.language.hasPrefix(filter) {
                print("\(v.language)\t\(v.name)\tquality=\(v.quality.rawValue)\t\(v.identifier)")
            }
            exit(0)
        default: break
        }
    }

    // parse: [voiceArg] words... [-f file] [-n] [-d] [-- words...]
    var positional: [String] = []
    var file: String? = nil
    var debug = false, dry = false
    var firstIsBeforeDashes = false
    var i = 0
    while i < args.count {
        let a = args[i]
        if a == "--" { positional += args[(i + 1)...]; break }
        if a == "-f" || a == "--file" {
            guard i + 1 < args.count else { fail("speak: \(a) needs a file path") }
            file = args[i + 1]; i += 2; continue
        }
        if a == "-d" || a == "--debug" { debug = true; debugMode = true; i += 1; continue }
        if ["--rate", "--pitch", "--volume"].contains(a) {
            guard i + 1 < args.count, let x = Float(args[i + 1]) else { fail("speak: \(a) needs a number") }
            switch a {
            case "--rate": guard (0...1).contains(x) else { fail("speak: --rate must be 0...1 (default 0.5)") }; cliOverride.rate = x
            case "--pitch": guard (0.5...2).contains(x) else { fail("speak: --pitch must be 0.5...2 (default 1)") }; cliOverride.pitch = x
            default: guard (0...1).contains(x) else { fail("speak: --volume must be 0...1 (default 1)") }; cliOverride.volume = x
            }
            i += 2; continue
        }
        if a == "--smooth" { cliOverride.smoothPauses = true; i += 1; continue }
        if a == "--no-smooth" { cliOverride.smoothPauses = false; i += 1; continue }
        if a == "--raw" { ignoreSavedSettings = true; i += 1; continue }
        if a == "--mute-breaths" || a == "--no-mute-breaths" {   // removed: it did not work
            fail("speak: \(a) was removed; use --smooth (Smooth pauses, fewer breaths)")
        }
        if a == "-o" || a == "--output" {
            guard i + 1 < args.count else { fail("speak: \(a) needs a file path (.caf, .wav, .aiff)") }
            outputPath = args[i + 1]; i += 2; continue
        }
        if a == "-n" || a == "--dry-run" { dry = true; debug = true; i += 1; continue }
        if positional.isEmpty { firstIsBeforeDashes = true }
        positional.append(a); i += 1
    }
    var voiceArg: String? = nil
    if firstIsBeforeDashes, let first = positional.first, isVoiceArg(first) {
        let known = first.contains(".") || isInstalledLang(first)
        if known { voiceArg = first; positional.removeFirst() }
    }

    // text: file > words > stdin
    var text: String? = nil
    if let path = file {
        if !positional.isEmpty { fail("speak: give the text either as words or with -f, not both") }
        guard let d = FileManager.default.contents(atPath: (path as NSString).expandingTildeInPath) else {
            fail("speak: cannot read file \(path)")
        }
        text = String(decoding: d, as: UTF8.self)
    } else if !positional.isEmpty {
        text = positional.joined(separator: " ")
    } else if isatty(0) == 0 {
        text = readStdin()
    }
    let body = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    if let va = voiceArg {
        // a language or a voice was given: speak everything with it, no switching
        var voice: AVSpeechSynthesisVoice?
        var label: String
        if va.contains(".") {
            guard let v = AVSpeechSynthesisVoice(identifier: va) else { fail("speak: unknown voice identifier \(va)") }
            voice = v; label = v.language
        } else {
            voice = resolveVoice(code: va); label = normalizeCode(va)
        }
        let say = body.isEmpty ? samplePhrase(for: voice?.language ?? label) : body
        let st = settingsFor(voice?.identifier).summary
        print("lang=\(label) voice=\(voice?.name ?? "nil") id=\(voice?.identifier ?? "nil")" + (st.isEmpty ? "" : " settings=\(st)"))
        if dry { exit(0) }
        speakAndWait([(say, voice)])
        exit(0)
    }

    // auto mode
    if body.isEmpty { fail("speak: no text given (see `speak help`)") }
    let cands = autoCandidates()
    guard !cands.isEmpty else { fail("speak: no voices available for auto mode") }
    let segs = autoSegments(body, cands: cands)
    print("lang=auto segments=\(segs.count) voices=" + segs.map { $0.voice.name + "(" + $0.lang + ")" }.joined(separator: ","))
    if debug { for s in segs { err(describe(s)) } }
    if dry { exit(0) }
    speakAndWait(segs.map { ($0.text, $0.voice) })
    exit(0)
}

// MARK: - GUI (plain AppKit: SwiftUI does not load under the swift interpreter's JIT)

extension Array {
    /// nil instead of a crash for any out-of-range index (e.g. selectedRow == -1)
    subscript(safe i: Int) -> Element? { i >= 0 && i < count ? self[i] : nil }
}

func ident(_ v: NSView) -> String? { v.identifier?.rawValue }
func setIdent(_ v: NSView, _ s: String) { v.identifier = NSUserInterfaceItemIdentifier(s) }

struct VoiceInfo {
    let id: String
    let name: String
    let language: String
    let quality: Int
    var lid: String { id.lowercased() }
    var isNeural: Bool { lid.contains("natural") || lid.contains("neural") }
    var isGryphon: Bool { lid.contains("gryphon") }
    /// compact / super-compact, Eloquence and the old novelty voices (Albert, Bahh, Zarvox, ...)
    var isLow: Bool { lid.contains("compact") || lid.contains("eloquence") || lid.contains("speech.synthesis.voice") }
    /// 0 neural, 1 gryphon, 2 enhanced / premium, 3 the rest, 4 low quality
    var rank: Int { isNeural ? 0 : isGryphon ? 1 : quality >= 2 ? 2 : isLow ? 4 : 3 }
    var kind: String {
        if lid.contains("natural") { return "neural" }
        if lid.contains("neural") { return "neural" }
        if isGryphon { return "gryphon" }
        if quality >= 3 { return "premium" }
        if quality == 2 { return "enhanced" }
        if lid.contains("eloquence") { return "eloquence" }
        if lid.contains("super-compact") { return "super-compact" }
        if lid.contains("compact") { return "compact" }
        if lid.contains("speech.synthesis") { return "legacy" }
        return "standard"
    }
    var tail: String {
        var t = id
        for p in ["com.apple.", "ttsbundle.", "voice."] where t.hasPrefix(p) { t.removeFirst(p.count) }
        return t
    }
    var menuTitle: String { "\(name)  [\(kind)]  · \(tail)" }
    var tags: String {
        var t = [kind]
        if quality >= 3 && kind != "premium" { t.append("premium") }
        else if quality == 2 && kind != "enhanced" { t.append("enhanced") }
        return t.joined(separator: " · ")
    }
}

func rankOrder(_ a: VoiceInfo, _ b: VoiceInfo) -> Bool { (a.rank, a.name, a.id) < (b.rank, b.name, b.id) }

func regionOf(_ code: String) -> String? {
    let p = code.split(separator: "-")
    return p.count >= 2 ? String(p[1]) : nil
}

func countryName(_ r: String) -> String { Locale.current.localizedString(forRegionCode: r) ?? r }

func flag(_ r: String) -> String {
    guard r.count == 2, r.allSatisfy({ $0.isASCII && $0.isUppercase }) else { return "🌐" }
    return String(String.UnicodeScalarView(r.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
}

struct LangInfo {
    let code: String
    let voices: [VoiceInfo]       // ranked
    var title: String { Locale.current.localizedString(forIdentifier: code) ?? code }
    var region: String? { regionOf(code) }
    var hasGood: Bool { voices.contains { !$0.isLow } }
}

let autoKey = "auto"

final class FlippedView: NSView { override var isFlipped: Bool { true } }
final class SnapshotBackground: NSView {
    override func draw(_ r: NSRect) { NSColor.windowBackgroundColor.setFill(); r.fill() }
}

/// sliders of the ⚙ panel: key, title, range, default, step
let settingSpecs: [(key: String, title: String, lo: Double, hi: Double, def: Double, step: Double)] = [
    ("rate", "Rate", 0, 1, Double(AVSpeechUtteranceDefaultSpeechRate), 0.01),
    ("pitch", "Pitch", 0.5, 2, 1, 0.01),
    ("volume", "Volume", 0, 1, 1, 0.01),
    ("preDelay", "Pause before, s", 0, 3, 0, 0.05),
    ("postDelay", "Pause after, s", 0, 3, 0, 0.05),
]

final class GUIController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, AVSpeechSynthesizerDelegate, NSPopoverDelegate {
    var voiceSettings = Config.loadVoiceSettings()
    var popover: NSPopover? = nil
    var panelVoice: String? = nil
    weak var panelGear: NSButton? = nil
    var panelSliders: [String: NSSlider] = [:]
    var panelFields: [String: NSTextField] = [:]
    var panelChecks: [String: NSButton] = [:]
    let panelSample = NSTextField(string: "")
    /// custom preview text for every ▶ (session only, not saved); empty = each voice's sample phrase
    let previewField = NSTextField(string: "")
    let previewLabel = NSTextField(labelWithString: "Preview text:")
    var defaults = Config.load()
    var autoIDs = Config.loadAuto()
    var ui = Config.loadUI()
    var regions = Config.loadRegions()
    /// base language -> the locale a bare code currently resolves to (only bases with 2+ regions)
    var bareMap: [String: String] = [:]
    let regionRow = NSView()
    let regionLabel = NSTextField(labelWithString: "")
    let regionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    var autoChoice: [String: String] = [:]     // per locale: voice shown in the popup
    var playing: String? = nil
    var testPlaying = false
    var active = Set<ObjectIdentifier>()
    var copied: String? = nil
    var selected: String? = nil
    var search = ""
    /// true while the language list is reloaded / reselected programmatically: AppKit then posts
    /// selection notifications for stale row indexes, which must not change `selected`
    var syncing = false
    let all: [LangInfo]
    let flat: [VoiceInfo]
    let synth = AVSpeechSynthesizer()

    /// hide compact / Eloquence / legacy novelty voices (default on)
    var hideMechanic: Bool { ui["hideMechanic"] != "0" }
    var country: String? { ui["country"].flatMap { $0.isEmpty ? nil : $0 } }

    let window: NSWindow
    let searchField = NSSearchField()
    let countryPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let gearButton = NSButton(frame: .zero)
    let langTable = NSTableView()
    let voiceTable = NSTableView()
    let right = NSView()
    var voiceScroll = NSScrollView()
    let titleLabel = NSTextField(labelWithString: "")
    let statusLabel = NSTextField(labelWithString: "")
    let hintLabel = NSTextField(wrappingLabelWithString: "")
    let clearButton = NSButton(title: "Clear default", target: nil, action: nil)
    let testArea = NSView()
    let testField = NSTextField(string: "")
    /// the generated test text last put into testField; replaced when the auto languages change, unless edited
    var autoSample = ""
    let testButton = NSButton(title: "Play", target: nil, action: nil)
    let testResult = NSTextField(wrappingLabelWithString: "")

    override init() {
        let voices = AVSpeechSynthesisVoice.speechVoices().map {
            VoiceInfo(id: $0.identifier, name: $0.name, language: normalizeCode($0.language), quality: $0.quality.rawValue)
        }
        let groups = Dictionary(grouping: voices, by: { $0.language })
        let langs = groups.map { code, vs in LangInfo(code: code, voices: vs.sorted(by: rankOrder)) }
            .sorted { ($0.title, $0.code) < ($1.title, $1.code) }
        all = langs
        flat = langs.flatMap { $0.voices }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 660),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        synth.delegate = self
        build()
        selected = initialSelection()
        rebuildCountryPopup()
        reloadAll()
    }

    func persist() { Config.save(defaults: defaults, auto: autoIDs, ui: ui, regions: regions) }

    /// one window setting: in memory and on disk
    func setUI(_ key: String, _ value: String?) {
        ui[key] = value
        Config.setUI(key, value)
    }

    func rememberSelection() { if let s = selected, s != ui["selected"] { setUI("selected", s) } }

    /// the language row shown at launch: the last one picked (ui.selected, may be the Auto row) if it still exists;
    /// else the first macOS preferred language that has voices (full locale, then base language); else the first.
    /// reloadAll() then applies the country / mechanic filters as usual.
    func initialSelection() -> String? {
        if let s = ui["selected"], s == autoKey || all.contains(where: { $0.code == s }) { return s }
        for p in Locale.preferredLanguages {
            let code = normalizeCode(p.replacingOccurrences(of: "_", with: "-"))
            if let l = all.first(where: { $0.code == code }) { return l.code }
            let base = langPrefix(code)
            if let v = resolveVoice(code: base), let l = all.first(where: { $0.code == normalizeCode(v.language) }) { return l.code }
            if let l = all.first(where: { langPrefix($0.code) == base }) { return l.code }
        }
        return all.first?.code
    }

    /// installed locales of a base language ("en" -> en-AU, en-GB, ...)
    func regionsOf(_ base: String) -> [LangInfo] { all.filter { langPrefix($0.code) == base } }

    func computeBareMap() {
        var m: [String: String] = [:]
        for base in Set(all.map { langPrefix($0.code) }) where regionsOf(base).count >= 2 {
            if let v = resolveVoice(code: base) { m[base] = normalizeCode(v.language) }
        }
        bareMap = m
    }
    var isAuto: Bool { selected == autoKey }

    // MARK: layout
    func column(_ id: String) -> NSTableColumn {
        let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        c.resizingMask = .autoresizingMask
        return c
    }

    func scroll(_ table: NSTableView, _ frame: NSRect) -> NSScrollView {
        let s = NSScrollView(frame: frame)
        s.documentView = table
        s.hasVerticalScroller = true
        s.autoresizingMask = [.width, .height]
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        return s
    }

    func build() {
        window.title = "speak — voices"
        let content = window.contentView!
        let W = content.bounds.width, H = content.bounds.height
        let leftW: CGFloat = 290

        // left pane: search, country, show-all, languages
        let left = NSView(frame: NSRect(x: 0, y: 0, width: leftW, height: H))
        left.autoresizingMask = [.height, .maxXMargin]
        searchField.frame = NSRect(x: 8, y: H - 34, width: leftW - 16, height: 24)
        searchField.placeholderString = "Search language, country or voice"
        searchField.autoresizingMask = [.minYMargin]
        searchField.delegate = self
        countryPopup.frame = NSRect(x: 6, y: H - 64, width: leftW - 12, height: 26)
        countryPopup.autoresizingMask = [.minYMargin]
        countryPopup.target = self
        countryPopup.action = #selector(countryChanged)
        countryPopup.toolTip = "Show only languages of this country"
        langTable.addTableColumn(column("lang"))
        langTable.rowHeight = 36
        langTable.allowsEmptySelection = false
        let ls = scroll(langTable, NSRect(x: 0, y: 0, width: leftW, height: H - 70))
        langTable.tableColumns[0].width = leftW
        for v in [searchField, countryPopup, ls] as [NSView] { left.addSubview(v) }
        content.addSubview(left)

        // right pane
        let rx = leftW + 1
        right.frame = NSRect(x: rx, y: 0, width: W - rx, height: H)
        right.autoresizingMask = [.width, .height]
        let RW = right.bounds.width
        titleLabel.font = .boldSystemFont(ofSize: 18)
        titleLabel.frame = NSRect(x: 12, y: H - 40, width: RW - 60, height: 24)
        gearButton.frame = NSRect(x: RW - 38, y: H - 38, width: 26, height: 26)
        gearButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")
        gearButton.isBordered = false
        gearButton.imagePosition = .imageOnly
        gearButton.imageScaling = .scaleProportionallyUpOrDown
        gearButton.toolTip = "Settings"
        gearButton.target = self
        gearButton.action = #selector(gearClicked(_:))
        gearButton.autoresizingMask = [.minXMargin, .minYMargin]
        titleLabel.autoresizingMask = [.width, .minYMargin]
        statusLabel.frame = NSRect(x: 12, y: H - 66, width: RW - 150, height: 20)
        statusLabel.autoresizingMask = [.width, .minYMargin]
        statusLabel.lineBreakMode = .byTruncatingTail
        clearButton.frame = NSRect(x: RW - 130, y: H - 70, width: 118, height: 26)
        clearButton.bezelStyle = .rounded
        clearButton.target = self
        clearButton.action = #selector(clearClicked)
        clearButton.autoresizingMask = [.minXMargin, .minYMargin]
        hintLabel.frame = NSRect(x: 12, y: H - 106, width: RW - 24, height: 34)
        previewLabel.frame = NSRect(x: 12, y: H - 137, width: 90, height: 18)
        previewLabel.font = .systemFont(ofSize: 13)
        previewLabel.autoresizingMask = [.minYMargin]
        previewField.frame = NSRect(x: 104, y: H - 140, width: RW - 116, height: 24)
        previewField.placeholderString = "Custom text to preview (empty = default sample)"
        previewField.toolTip = "When filled, every ▶ and the copy icon use this text instead of the sample phrase (not saved)"
        previewField.autoresizingMask = [.width, .minYMargin]
        previewField.usesSingleLineMode = true
        previewField.cell?.isScrollable = true
        right.addSubview(previewLabel); right.addSubview(previewField)
        regionRow.frame = NSRect(x: 0, y: H - 176, width: RW, height: 30)
        regionRow.autoresizingMask = [.width, .minYMargin]
        regionLabel.frame = NSRect(x: 12, y: 6, width: 190, height: 18)
        regionLabel.font = .systemFont(ofSize: 13)
        regionPopup.frame = NSRect(x: 205, y: 2, width: min(480, RW - 220), height: 26)
        regionPopup.target = self
        regionPopup.action = #selector(regionChanged)
        regionPopup.toolTip = "Which region a short language code (speak en \"…\") uses"
        regionRow.addSubview(regionLabel); regionRow.addSubview(regionPopup)
        regionRow.isHidden = true
        right.addSubview(regionRow)
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.autoresizingMask = [.width, .minYMargin]
        voiceTable.addTableColumn(column("voice"))
        voiceTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        voiceTable.style = .plain
        voiceTable.rowHeight = 50
        voiceScroll = scroll(voiceTable, NSRect(x: 0, y: 0, width: RW, height: H - 146))
        voiceTable.tableColumns[0].width = RW
        for v in [titleLabel, gearButton, statusLabel, clearButton, hintLabel, voiceScroll] as [NSView] { right.addSubview(v) }

        // auto-mode test area (bottom of the right pane)
        testArea.frame = NSRect(x: 0, y: 0, width: RW, height: 84)
        testArea.autoresizingMask = [.width]
        testField.frame = NSRect(x: 12, y: 50, width: RW - 110, height: 24)
        testField.autoresizingMask = [.width]
        testField.placeholderString = "Type a mixed-language phrase to test"
        testButton.frame = NSRect(x: RW - 90, y: 48, width: 78, height: 28)
        testButton.bezelStyle = .rounded
        testButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")
        testButton.imagePosition = .imageLeft
        testButton.target = self
        testButton.action = #selector(testClicked)
        testButton.autoresizingMask = [.minXMargin]
        testResult.frame = NSRect(x: 12, y: 4, width: RW - 24, height: 40)
        testResult.font = .systemFont(ofSize: 11)
        testResult.textColor = .secondaryLabelColor
        testResult.autoresizingMask = [.width]
        for v in [testField, testButton, testResult] as [NSView] { testArea.addSubview(v) }
        right.addSubview(testArea)
        content.addSubview(right)

        let sep = NSBox(frame: NSRect(x: leftW, y: 0, width: 1, height: H))
        sep.boxType = .separator
        sep.autoresizingMask = [.height, .maxXMargin]
        content.addSubview(sep)
    }

    /// "All countries", then the countries of checked / default languages, then all others by name
    func rebuildCountryPopup() {
        let regions = Set(all.compactMap { $0.region })
        var pinned = Set(autoIDs.compactMap { voice($0).flatMap { regionOf($0.language) } })
        for k in defaults.keys { if let r = regionOf(k) { pinned.insert(r) } }
        pinned = pinned.intersection(regions)
        let byName: (String, String) -> Bool = { countryName($0) < countryName($1) }
        countryPopup.removeAllItems()
        let menu = countryPopup.menu!
        func add(_ title: String, _ r: String?) {
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            it.representedObject = r
            menu.addItem(it)
        }
        add("🌍 All countries", nil)
        if !pinned.isEmpty {
            menu.addItem(.separator())
            for r in pinned.sorted(by: byName) { add("\(flag(r)) \(countryName(r)) (\(r))", r) }
        }
        menu.addItem(.separator())
        for r in regions.subtracting(pinned).sorted(by: byName) { add("\(flag(r)) \(countryName(r)) (\(r))", r) }
        if let c = country, let it = menu.items.first(where: { ($0.representedObject as? String) == c }) {
            countryPopup.select(it)
        } else {
            countryPopup.selectItem(at: 0)
        }
    }

    // MARK: data
    var q: String { search.trimmingCharacters(in: .whitespaces).lowercased() }

    func countryOK(_ l: LangInfo) -> Bool { country == nil || l.region == country }

    func langMatches(_ l: LangInfo) -> Bool {
        q.isEmpty || l.code.lowercased().contains(q) || l.title.lowercased().contains(q)
            || (l.region.map { countryName($0).lowercased().contains(q) } ?? false)
    }

    /// voices shown for a language: mechanical ones hidden while "Hide mechanic voices" is on
    func visibleVoices(_ l: LangInfo) -> [VoiceInfo] {
        hideMechanic ? l.voices.filter { !$0.isLow } : l.voices
    }

    func matching(_ l: LangInfo) -> [VoiceInfo] {
        let vs = visibleVoices(l)
        if langMatches(l) { return vs }
        return vs.filter { $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q) }
    }

    /// left list
    var languages: [LangInfo] {
        all.filter { countryOK($0) && (!hideMechanic || $0.hasGood) && (langMatches($0) || !matching($0).isEmpty) }
    }

    func isChecked(_ l: LangInfo) -> Bool { autoIDs.contains { voice($0)?.language == l.code } }

    /// auto rows: checked first, then alphabetically; languages with only mechanical voices hidden while hiding them
    var autoLangs: [LangInfo] {
        let ls = all.filter { l in
            countryOK(l) && (langMatches(l) || !matching(l).isEmpty) && (!hideMechanic || l.hasGood || isChecked(l))
        }
        return ls.filter { isChecked($0) } + ls.filter { !isChecked($0) }
    }

    var currentVoices: [VoiceInfo] {
        guard let code = selected, let l = all.first(where: { $0.code == code }) else { return [] }
        return matching(l)
    }

    func langInfo(_ code: String?) -> LangInfo? {
        guard let code = code else { return nil }
        return all.first { $0.code == code }
    }

    func voice(_ id: String?) -> VoiceInfo? {
        guard let id = id else { return nil }
        return flat.first { $0.id == id }
    }

    func choice(_ l: LangInfo) -> String {
        if let c = autoChoice[l.code] { return c }
        if let a = autoIDs.first(where: { voice($0)?.language == l.code }) { return a }
        if let d = defaults[l.code], voice(d) != nil { return d }
        return visibleVoices(l).first?.id ?? l.voices.first?.id ?? ""
    }

    func rowCode(_ row: Int) -> String? {
        if row == 0 { return autoKey }
        return languages[safe: row - 1]?.code
    }

    func selectLangRow() {
        guard let sel = selected else { return }
        let wasSyncing = syncing
        syncing = true
        defer { syncing = wasSyncing }
        if sel == autoKey { langTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false); return }
        if let i = languages.firstIndex(where: { $0.code == sel }) {
            langTable.selectRowIndexes(IndexSet(integer: i + 1), byExtendingSelection: false)
        }
    }

    func reloadLangTable() {
        computeBareMap()
        syncing = true
        langTable.reloadData()
        selectLangRow()
        syncing = false
    }

    func reloadAll() {
        computeBareMap()
        syncing = true
        defer { syncing = false }
        langTable.reloadData()
        if let sel = selected, sel != autoKey, !languages.contains(where: { $0.code == sel }) {
            selected = languages.first?.code ?? autoKey
        }
        selectLangRow()
        reloadDetail()
    }

    func reloadDetail() {
        voiceTable.sizeLastColumnToFit()
        voiceTable.reloadData()
        let RW = right.bounds.width, H = right.bounds.height
        let testH: CGFloat = isAuto ? 84 : 0
        testArea.isHidden = !isAuto
        // "Short code en means: [en-GB]" row, for languages with 2+ visible regions
        var showRegion = false
        if !isAuto, let code = selected, code != autoKey {
            let base = langPrefix(code)
            showRegion = languages.filter { langPrefix($0.code) == base }.count >= 2
            if showRegion { fillRegionPopup(base) }
        }
        regionRow.isHidden = !showRegion
        voiceScroll.frame = NSRect(x: 0, y: testH, width: RW, height: H - 146 - testH - (showRegion ? 36 : 0))
        if isAuto {
            let sample = autoSampleText(autoCandidates(ids: autoIDs))
            if testField.stringValue.isEmpty || testField.stringValue == autoSample { testField.stringValue = sample }
            autoSample = sample
            titleLabel.stringValue = "★ Auto mode — mixed-language text"
            hintLabel.stringValue = "Used by `speak \"text\"` (and pipes / files) when no language or voice is passed: the text is split by language and each part is spoken with its voice. Tick a language and pick its voice; one voice per language (en-US replaces en-GB). Saved in \(Config.path)"
            if autoIDs.isEmpty {
                let codes = fallbackLangCodes().joined(separator: ",")
                statusLabel.stringValue = "Nothing chosen — using the default voices for \(codes)"
                statusLabel.textColor = .secondaryLabelColor
                clearButton.isHidden = true
            } else {
                statusLabel.stringValue = "In auto mode: " + autoIDs.compactMap { voice($0) }
                    .map { "\($0.language) \($0.name) [\($0.kind)]" }.joined(separator: ",  ")
                statusLabel.textColor = .labelColor
                clearButton.title = "Clear auto"
                clearButton.isHidden = false
            }
            return
        }
        guard let code = selected, let l = all.first(where: { $0.code == code }) else {
            titleLabel.stringValue = "Select a language"; statusLabel.stringValue = ""; hintLabel.stringValue = ""
            clearButton.isHidden = true
            return
        }
        titleLabel.stringValue = "\(l.code) · \(l.title)"
        let hidden = l.voices.count - visibleVoices(l).count
        let base = langPrefix(code)
        let bareNote = regionsOf(base).count >= 2
            ? (bareMap[base] == code ? " and `speak \(base) \"…\"` (this region is what “\(base)” means)" : "; `speak \(base) \"…\"` uses the region chosen below")
            : " and `speak \(base) \"…\"`"
        hintLabel.stringValue = "The default is used by `speak \(code) \"…\"`\(bareNote) (no language switching). Saved in \(Config.path)"
            + (hidden > 0 ? "\n\(hidden) mechanical voice(s) hidden (⚙ → Hide mechanic voices)." : "")
        if let dv = voice(defaults[code]) {
            statusLabel.stringValue = "Default: \(dv.name) [\(dv.kind)]   (\(dv.id))"
            statusLabel.textColor = .labelColor
            clearButton.title = "Clear default"
            clearButton.isHidden = false
        } else {
            let fb = systemVoice(for: code)
            statusLabel.stringValue = "No default chosen — system fallback: \(fb?.name ?? "none") (\(fb?.identifier ?? "-"))"
            statusLabel.textColor = .secondaryLabelColor
            clearButton.isHidden = true
        }
    }

    // MARK: table
    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === langTable { return languages.count + 1 }
        return isAuto ? autoLangs.count : currentVoices.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        tableView === langTable ? 36 : (isAuto ? 40 : 50)
    }

    func label(_ s: String, size: CGFloat, bold: Bool = false, color: NSColor = .labelColor, mono: Bool = false) -> NSTextField {
        let t = NSTextField(labelWithString: s)
        t.font = mono ? .monospacedSystemFont(ofSize: size, weight: .regular)
                      : (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
        t.textColor = color
        t.lineBreakMode = .byTruncatingMiddle
        return t
    }

    func iconButton(_ symbol: String, tip: String, action: Selector, tag: Int, x: CGFloat, y: CGFloat = 11) -> NSButton {
        let b = NSButton(frame: NSRect(x: x, y: y, width: 28, height: 28))
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        b.isBordered = false
        b.imagePosition = .imageOnly
        b.imageScaling = .scaleProportionallyUpOrDown
        b.toolTip = tip
        b.tag = tag
        b.target = self
        b.action = action
        b.autoresizingMask = [.minXMargin]
        return b
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === langTable {
            guard let code = rowCode(row) else { return nil }
            let v = NSView(frame: NSRect(x: 0, y: 0, width: 290, height: 36))
            let a: NSTextField, b: NSTextField
            if code == autoKey {
                a = label("★ Auto mode", size: 13, bold: !autoIDs.isEmpty)   // bold = configured
                b = label("mixed-language text, switches voices", size: 11, color: .secondaryLabelColor)
            } else {
                guard let l = languages[safe: row - 1] else { return nil }
                a = label((l.region.map { flag($0) + " " } ?? "") + l.code, size: 13, bold: defaults[l.code] != nil)   // bold = has a default
                b = label(l.title, size: 11, color: .secondaryLabelColor)
                let base = langPrefix(l.code)
                if bareMap[base] == l.code {
                    // the region a short code resolves to
                    a.sizeToFit()
                    let t = label("← \(base)", size: 10, color: .secondaryLabelColor)
                    t.toolTip = "speak \(base) \"…\" uses \(l.code)"
                    t.frame = NSRect(x: 8 + a.frame.width + 6, y: 18, width: 60, height: 14)
                    v.addSubview(t)
                }
            }
            a.frame = NSRect(x: 8, y: 17, width: 270, height: 16)
            b.frame = NSRect(x: 8, y: 2, width: 270, height: 14)
            v.addSubview(a); v.addSubview(b)
            return v
        }
        return isAuto ? autoRow(row) : voiceRow(row)
    }

    func autoRow(_ row: Int) -> NSView? {
        guard let l = autoLangs[safe: row] else { return nil }
        let W = voiceScroll.contentSize.width
        let v = NSView(frame: NSRect(x: 0, y: 0, width: W, height: 40))
        let on = isChecked(l)
        let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(autoChecked(_:)))
        box.frame = NSRect(x: 8, y: 10, width: 22, height: 20)
        box.state = on ? .on : .off
        setIdent(box, l.code)
        box.toolTip = "Use \(l.code) in auto mode"
        v.addSubview(box)
        let a = label((l.region.map { flag($0) + " " } ?? "") + l.code, size: 13, bold: true)
        a.frame = NSRect(x: 34, y: 20, width: 200, height: 16)
        let b = label(l.title, size: 11, color: .secondaryLabelColor)
        b.frame = NSRect(x: 34, y: 5, width: 200, height: 14)
        v.addSubview(a); v.addSubview(b)

        let popup = NSPopUpButton(frame: NSRect(x: 240, y: 7, width: max(200, W - 240 - 50), height: 26), pullsDown: false)
        popup.autoresizingMask = [.width]
        let chosen = choice(l)
        var vs = visibleVoices(l)
        if !vs.contains(where: { $0.id == chosen }), let cv = voice(chosen) { vs.append(cv) }
        for vi in vs {
            let it = NSMenuItem(title: vi.menuTitle, action: nil, keyEquivalent: "")
            it.representedObject = vi.id
            popup.menu?.addItem(it)
        }
        if let it = popup.menu?.items.first(where: { ($0.representedObject as? String) == chosen }) { popup.select(it) }
        setIdent(popup, l.code)
        popup.target = self
        popup.action = #selector(autoPopupChanged(_:))
        popup.isEnabled = true
        v.addSubview(popup)
        let play = iconButton(playing == chosen ? "stop.circle" : "play.circle", tip: "Preview this voice",
                              action: #selector(autoPlay(_:)), tag: row, x: W - 40, y: 6)
        setIdent(play, l.code)
        v.addSubview(play)
        return v
    }

    func voiceRow(_ row: Int) -> NSView? {
        guard let vi = currentVoices[safe: row] else { return nil }
        let on = defaults[vi.language] == vi.id
        let W = voiceScroll.contentSize.width
        let v = NSView(frame: NSRect(x: 0, y: 0, width: W, height: 50))
        let ctl = NSButton(radioButtonWithTitle: "", target: self, action: #selector(defaultClicked(_:)))
        ctl.toolTip = "Use as the default voice for \(vi.language)"
        ctl.frame = NSRect(x: 8, y: 15, width: 22, height: 20)
        ctl.state = on ? .on : .off
        setIdent(ctl, vi.id)
        v.addSubview(ctl)

        let name = label(vi.name, size: 13, bold: true)
        name.sizeToFit()
        name.frame.origin = NSPoint(x: 38, y: 28)
        let tags = label("[\(vi.tags)]" + (on ? "  ·  DEFAULT" : ""), size: 11, color: on ? .controlAccentColor : .secondaryLabelColor)
        tags.sizeToFit()
        tags.frame.origin = NSPoint(x: name.frame.maxX + 8, y: 28)
        let ident = label(vi.id, size: 11, color: .secondaryLabelColor, mono: true)
        ident.isSelectable = true
        ident.frame = NSRect(x: 38, y: 6, width: max(100, W - 38 - 124), height: 16)
        ident.autoresizingMask = [.width]
        v.addSubview(name); v.addSubview(tags); v.addSubview(ident)

        let play = iconButton(playing == vi.id ? "stop.circle" : "play.circle", tip: "Play a sample phrase",
                              action: #selector(playClicked(_:)), tag: row, x: W - 70)
        let copy = iconButton(copied == vi.id ? "checkmark" : "doc.on.doc", tip: "Copy: " + copyCommand(vi),
                              action: #selector(copyClicked(_:)), tag: row, x: W - 36)
        let gear = iconButton("gearshape", tip: "", action: #selector(rowGearClicked(_:)), tag: row, x: W - 104)
        styleGear(gear, vi.id)
        setIdent(play, vi.id); setIdent(copy, vi.id); setIdent(gear, vi.id)
        v.addSubview(gear); v.addSubview(play); v.addSubview(copy)
        return v
    }

    func tableViewSelectionDidChange(_ n: Notification) {
        guard (n.object as? NSTableView) === langTable, !syncing else { return }
        // selectedRow is -1 after a click on empty space / a deselect: keep the current selection
        guard let code = rowCode(langTable.selectedRow) else { selectLangRow(); return }
        if code != selected { selected = code; setUI("selected", code); reloadDetail() }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { tableView === langTable }

    // MARK: actions
    func refreshAfterChange() {
        persist()
        rebuildCountryPopup()
        reloadLangTable(); reloadDetail()
    }

    @objc func defaultClicked(_ s: NSButton) {
        guard let vi = voice(ident(s)) else { return }
        defaults[vi.language] = vi.id
        refreshAfterChange()
    }

    /// put `id` into the auto list, replacing any voice of the same language (keeps the position)
    func setAuto(_ id: String) {
        guard let vi = voice(id) else { return }
        let lang = langPrefix(vi.language)
        if let i = autoIDs.firstIndex(where: { voice($0).map { langPrefix($0.language) == lang } ?? false }) {
            autoIDs[i] = id
            autoIDs.removeAll { $0 != id && (voice($0).map { langPrefix($0.language) == lang } ?? true) }
        } else {
            autoIDs.removeAll { voice($0) == nil }
            autoIDs.append(id)
        }
    }

    @objc func autoChecked(_ s: NSButton) {
        guard let l = langInfo(ident(s)) else { return }
        if s.state == .on { setAuto(choice(l)) } else { autoIDs.removeAll { voice($0)?.language == l.code } }
        refreshAfterChange()
    }

    @objc func autoPopupChanged(_ s: NSPopUpButton) {
        guard let l = langInfo(ident(s)), let id = s.selectedItem?.representedObject as? String, voice(id) != nil else { return }
        autoChoice[l.code] = id
        if isChecked(l) { setAuto(id); refreshAfterChange() }
    }

    @objc func autoPlay(_ s: NSButton) {
        guard let l = langInfo(ident(s)), let vi = voice(choice(l)) else { return }
        playSample(vi)
    }

    @objc func clearClicked() {
        if isAuto { autoIDs = [] }
        else if let code = selected { defaults[code] = nil }
        refreshAfterChange()
    }

    @objc func countryChanged() {
        setUI("country", (countryPopup.selectedItem?.representedObject as? String) ?? "")
        reloadAll()
        rememberSelection()   // a filter may have moved the selection: save what is shown
    }

    func fillRegionPopup(_ base: String) {
        let regs = regionsOf(base)
        let withDef = regs.filter { voice(defaults[$0.code]) != nil }.sorted { $0.code < $1.code }
        let rest = regs.filter { voice(defaults[$0.code]) == nil }
            .sorted { countryName($0.region ?? "") < countryName($1.region ?? "") }
        regionPopup.removeAllItems()
        let menu = regionPopup.menu!
        func add(_ l: LangInfo) {
            let f = l.region.map { flag($0) + " " } ?? ""
            var t = "\(f)\(l.code)  \(l.region.map { countryName($0) } ?? l.title)"
            if let dv = voice(defaults[l.code]) { t += "  —  \(dv.name) [\(dv.kind)]" }
            let it = NSMenuItem(title: t, action: nil, keyEquivalent: "")
            it.representedObject = l.code
            menu.addItem(it)
        }
        withDef.forEach(add)
        if !withDef.isEmpty && !rest.isEmpty { menu.addItem(.separator()) }
        rest.forEach(add)
        let current = regions[base] ?? bareMap[base]
        if let it = menu.items.first(where: { ($0.representedObject as? String) == current }) { regionPopup.select(it) }
        regionLabel.stringValue = "Short code “\(base)” means:"
    }

    @objc func regionChanged() {
        guard let code = regionPopup.selectedItem?.representedObject as? String else { return }
        regions[langPrefix(code)] = code
        persist()
        reloadLangTable(); reloadDetail()
    }

    @objc func gearClicked(_ s: NSButton) {
        let m = NSMenu()
        let it = NSMenuItem(title: "Hide mechanic voices", action: #selector(toggleHideMechanic), keyEquivalent: "")
        it.target = self
        it.state = hideMechanic ? .on : .off
        it.toolTip = "Hide Eloquence, compact / super-compact and the old novelty voices (Albert, Bahh, Zarvox, …)"
        m.addItem(it)
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: s.bounds.height + 4), in: s)
    }

    @objc func toggleHideMechanic() {
        setUI("hideMechanic", hideMechanic ? "0" : "1")
        reloadAll()
        rememberSelection()   // a filter may have moved the selection: save what is shown
    }

    func stopAll() {
        active.removeAll()
        synth.stopSpeaking(at: .immediate)
        playing = nil
        testPlaying = false
        testButton.title = "Play"
    }

    func endPlayback() {
        playing = nil
        testPlaying = false
        testButton.title = "Play"
        if popover == nil { voiceTable.reloadData() }
    }

    /// the custom preview text if filled, else the voice's sample phrase
    func previewText(_ vi: VoiceInfo) -> String {
        let t = previewField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? samplePhrase(for: vi.language) : t
    }

    func playSample(_ vi: VoiceInfo) {
        if playing == vi.id { stopAll(); if popover == nil { voiceTable.reloadData() }; return }
        stopAll()
        let say = previewText(vi)
        let u = makeUtterance(say, voice: AVSpeechSynthesisVoice(identifier: vi.id),
                              settings: voiceSettings[vi.id] ?? VoiceSettings())
        playing = vi.id
        active.insert(ObjectIdentifier(u))
        synth.speak(u)
        if popover == nil { voiceTable.reloadData() }
    }

    @objc func playClicked(_ s: NSButton) {
        guard let vi = voice(ident(s)) else { return }
        playSample(vi)
    }

    func testSegments() -> [Segment] {
        let text = testField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let segs = autoSegments(text, cands: autoCandidates(ids: autoIDs))
        testResult.stringValue = segs.map { "\($0.lang) → \($0.voice.name): “\($0.text.trimmingCharacters(in: .whitespaces))”" }.joined(separator: "   |   ")
        return segs
    }

    @objc func testClicked() {
        if testPlaying { stopAll(); return }
        stopAll()
        let segs = testSegments()
        for sg in segs {
            let u = makeUtterance(sg.text, voice: sg.voice, settings: voiceSettings[sg.voice.identifier] ?? VoiceSettings())
            active.insert(ObjectIdentifier(u))
            synth.speak(u)
        }
        testPlaying = !segs.isEmpty
        if testPlaying { testButton.title = "Stop" }
    }

    // MARK: per-voice settings (⚙ on a voice row)
    func styleGear(_ b: NSButton, _ id: String) {
        let st = voiceSettings[id]
        let custom = !(st?.isEmpty ?? true)
        b.image = NSImage(systemSymbolName: custom ? "gearshape.fill" : "gearshape", accessibilityDescription: "Voice settings")
        b.contentTintColor = custom ? .controlAccentColor : nil
        b.toolTip = custom ? "Voice settings: \(st!.summary)" : "Voice settings (rate, pitch, volume, pauses …)"
    }

    @objc func rowGearClicked(_ s: NSButton) {
        guard let vi = voice(ident(s)) else { return }
        openPanel(vi, anchor: s)
    }

    func value(_ st: VoiceSettings, _ key: String) -> Double? {
        switch key {
        case "rate": return st.rate.map(Double.init)
        case "pitch": return st.pitch.map(Double.init)
        case "volume": return st.volume.map(Double.init)
        case "preDelay": return st.preDelay
        case "postDelay": return st.postDelay
        default: return nil
        }
    }

    func panelView(_ vi: VoiceInfo) -> NSView {
        let W: CGFloat = 470
        let v = FlippedView(frame: NSRect(x: 0, y: 0, width: W, height: 10))
        var y: CGFloat = 12
        let title = label("\(vi.name)  [\(vi.tags)]", size: 14, bold: true)
        title.frame = NSRect(x: 14, y: y, width: W - 28, height: 18); v.addSubview(title); y += 20
        let idl = label(vi.id, size: 11, color: .secondaryLabelColor, mono: true)
        idl.isSelectable = true
        idl.frame = NSRect(x: 14, y: y, width: W - 28, height: 16); v.addSubview(idl); y += 26
        let natural = vi.lid.contains("natural")
        panelSliders = [:]; panelFields = [:]; panelChecks = [:]
        for sp in settingSpecs {
            let t = label(sp.title, size: 12)
            t.frame = NSRect(x: 14, y: y + 3, width: 110, height: 16); v.addSubview(t)
            let sl = NSSlider(value: sp.def, minValue: sp.lo, maxValue: sp.hi, target: self, action: #selector(panelSliderMoved(_:)))
            sl.frame = NSRect(x: 126, y: y, width: 180, height: 22); sl.isContinuous = true
            setIdent(sl, sp.key); v.addSubview(sl); panelSliders[sp.key] = sl
            let f = NSTextField(string: "")
            f.frame = NSRect(x: 314, y: y, width: 54, height: 22); f.alignment = .right
            f.target = self; f.action = #selector(panelFieldEdited(_:))
            setIdent(f, sp.key); v.addSubview(f); panelFields[sp.key] = f
            let d = label(sp.key.hasSuffix("Delay") ? String(format: "default %.0f", sp.def) : String(format: "default %.2f", sp.def),
                          size: 10, color: .secondaryLabelColor)
            d.frame = NSRect(x: 374, y: y + 4, width: 90, height: 14); v.addSubview(d)
            y += 28
            if sp.key == "pitch" && natural {
                // verified with speak_lab/pitchcheck.swift: identical audio at 1.0 and 1.3 for en-US-G, Nora, Martha
                let n = label("Neural voices ignore pitch (measured: identical audio)", size: 10, color: .systemOrange)
                n.frame = NSRect(x: 126, y: y - 6, width: 330, height: 14); v.addSubview(n); y += 12
            }
        }
        y += 4
        func check(_ key: String, _ title: String, _ note: String, lines: CGFloat = 2) {
            let b = NSButton(checkboxWithTitle: title, target: self, action: #selector(panelChecked(_:)))
            b.frame = NSRect(x: 12, y: y, width: W - 24, height: 18)
            setIdent(b, key); v.addSubview(b); panelChecks[key] = b; y += 19
            let n = NSTextField(wrappingLabelWithString: note)
            n.font = .systemFont(ofSize: 10); n.textColor = .secondaryLabelColor
            n.frame = NSRect(x: 32, y: y, width: W - 46, height: 14 * lines); v.addSubview(n); y += 14 * lines + 4
        }
        check("smoothPauses", "Smooth pauses (fewer breaths)",
              "Sentence ends become commas, so neural voices do not inhale between sentences (measured on en-US-G). ! and ? lose their intonation.")
        check("systemSettings", "Use system Spoken Content settings",
              "macOS then speaks with the voice and rate from System Settings › Accessibility › Read & Speak (Spoken Content), not this voice (measured: en-US-G became Nora).", lines: 3)
        y += 2
        panelSample.stringValue = previewText(vi)   // starts with the custom text; editing it here wins for Preview
        panelSample.frame = NSRect(x: 14, y: y, width: W - 28, height: 24)
        panelSample.placeholderString = "Text to preview"
        v.addSubview(panelSample); y += 32
        let prev = NSButton(title: "Preview", target: self, action: #selector(panelPreview))
        prev.bezelStyle = .rounded
        prev.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Preview"); prev.imagePosition = .imageLeft
        prev.frame = NSRect(x: 10, y: y, width: 110, height: 28); v.addSubview(prev)
        let reset = NSButton(title: "Reset", target: self, action: #selector(panelReset))
        reset.bezelStyle = .rounded
        reset.toolTip = "Remove all settings of this voice (back to the system defaults)"
        reset.frame = NSRect(x: 124, y: y, width: 90, height: 28); v.addSubview(reset)
        let cli = label("CLI flags (--rate, --smooth, …) override these", size: 10, color: .secondaryLabelColor)
        cli.frame = NSRect(x: 222, y: y + 7, width: W - 230, height: 14); v.addSubview(cli)
        y += 40
        v.frame.size.height = y
        return v
    }

    func refreshPanel() {
        guard let id = panelVoice else { return }
        let st = voiceSettings[id] ?? VoiceSettings()
        for sp in settingSpecs {
            let x = value(st, sp.key) ?? sp.def
            panelSliders[sp.key]?.doubleValue = x
            panelFields[sp.key]?.stringValue = String(format: "%.2f", x)
            panelFields[sp.key]?.font = value(st, sp.key) == nil ? .systemFont(ofSize: 12) : .boldSystemFont(ofSize: 12)
        }
        panelChecks["smoothPauses"]?.state = st.smoothPauses == true ? .on : .off
        panelChecks["systemSettings"]?.state = st.systemSettings == true ? .on : .off
        if let g = panelGear { styleGear(g, id) }
    }

    func openPanel(_ vi: VoiceInfo, anchor: NSView) {
        popover?.close()
        panelVoice = vi.id
        panelGear = anchor as? NSButton
        let vc = NSViewController()
        vc.view = panelView(vi)
        let p = NSPopover()
        p.contentViewController = vc
        p.contentSize = vc.view.frame.size
        p.behavior = .transient
        p.delegate = self
        popover = p
        refreshPanel()
        p.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxX)
    }

    func popoverDidClose(_ n: Notification) {
        guard (n.object as? NSPopover) === popover else { return }
        popover = nil; panelVoice = nil; panelGear = nil
        voiceTable.reloadData()
    }

    func store(_ st: VoiceSettings) {
        guard let id = panelVoice else { return }
        voiceSettings[id] = st.isEmpty ? nil : st
        Config.saveVoiceSettings(voiceSettings)
        refreshPanel()
    }

    func setValue(_ key: String, _ raw: Double) {
        guard let id = panelVoice, let sp = settingSpecs.first(where: { $0.key == key }) else { return }
        let x = min(sp.hi, max(sp.lo, (raw / sp.step).rounded() * sp.step))
        let isDef = abs(x - sp.def) < sp.step / 2
        var st = voiceSettings[id] ?? VoiceSettings()
        switch key {
        case "rate": st.rate = isDef ? nil : Float(x)
        case "pitch": st.pitch = isDef ? nil : Float(x)
        case "volume": st.volume = isDef ? nil : Float(x)
        case "preDelay": st.preDelay = isDef ? nil : x
        case "postDelay": st.postDelay = isDef ? nil : x
        default: return
        }
        store(st)
    }

    @objc func panelSliderMoved(_ s: NSSlider) { if let k = ident(s) { setValue(k, s.doubleValue) } }

    @objc func panelFieldEdited(_ f: NSTextField) {
        guard let k = ident(f) else { return }
        if let x = Double(f.stringValue.replacingOccurrences(of: ",", with: ".")) { setValue(k, x) } else { refreshPanel() }
    }

    @objc func panelChecked(_ b: NSButton) {
        guard let id = panelVoice, let k = ident(b) else { return }
        var st = voiceSettings[id] ?? VoiceSettings()
        let on: Bool? = b.state == .on ? true : nil
        if k == "smoothPauses" { st.smoothPauses = on } else if k == "systemSettings" { st.systemSettings = on }
        store(st)
    }

    @objc func panelReset() {
        guard let id = panelVoice else { return }
        voiceSettings[id] = nil
        Config.saveVoiceSettings(voiceSettings)
        refreshPanel()
    }

    @objc func panelPreview() {
        guard let id = panelVoice, let vi = voice(id) else { return }
        stopAll()
        let text = panelSample.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let say = text.isEmpty ? samplePhrase(for: vi.language) : text
        let u = makeUtterance(say, voice: AVSpeechSynthesisVoice(identifier: id), settings: voiceSettings[id] ?? VoiceSettings())
        active.insert(ObjectIdentifier(u))
        synth.speak(u)
    }

    func copyCommand(_ vi: VoiceInfo) -> String {
        "speak \(shellQuote(vi.id)) \(shellQuote(previewText(vi)))"
    }

    @objc func copyClicked(_ s: NSButton) {
        guard let vi = voice(ident(s)) else { return }
        let cmd = copyCommand(vi)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
        copied = vi.id
        voiceTable.reloadData()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.copied == vi.id { self?.copied = nil; self?.voiceTable.reloadData() }
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSSearchField) === searchField else { return }
        search = searchField.stringValue
        reloadAll()
    }

    func utteranceEnded(_ u: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.active.remove(ObjectIdentifier(u)) != nil, self.active.isEmpty else { return }
            self.playing = nil
            self.testPlaying = false
            self.testButton.title = "Play"
            // a reload would remove the row the ⚙ popover is attached to; it reloads when it closes
            if self.popover == nil { self.voiceTable.reloadData() }
        }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { utteranceEnded(u) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { utteranceEnded(u) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

func runGUI() -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = AppDelegate()
    app.delegate = delegate

    let mainMenu = NSMenu()
    let appItem = NSMenuItem(); mainMenu.addItem(appItem)
    let appMenu = NSMenu(); appItem.submenu = appMenu
    appMenu.addItem(withTitle: "Quit speak", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let editItem = NSMenuItem(); mainMenu.addItem(editItem)
    let editMenu = NSMenu(title: "Edit"); editItem.submenu = editMenu
    editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    app.mainMenu = mainMenu

    let snapshotMode = ProcessInfo.processInfo.environment["SPEAK_SNAPSHOT"] != nil
    // snapshot mode must never receive the user's keystrokes or clicks: no Dock icon, cannot activate,
    // window far off-screen, ignores the mouse, search field not editable
    if snapshotMode { app.setActivationPolicy(.prohibited) }
    let ctl = GUIController()
    ctl.window.center()
    if snapshotMode {
        ctl.searchField.isEditable = false
        ctl.previewField.isEditable = false
        ctl.window.ignoresMouseEvents = true
        ctl.window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        ctl.window.orderBack(nil)
    } else {
        ctl.window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
    }
    // development aid: SPEAK_SNAPSHOT=/tmp/x writes a few PNGs of the window (/tmp/x-*.png) and quits.
    // It changes the window settings, so use it with SPEAK_CONFIG pointing at a scratch file.
    if let snap = ProcessInfo.processInfo.environment["SPEAK_SNAPSHOT"] {
        func shot(_ suffix: String) {
            guard let v = ctl.window.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(snap)-\(suffix).png"))
        }
        func panelShot(_ suffix: String) {
            guard let v = ctl.popover?.contentViewController?.view else { err("snapshot: no popover for \(suffix)"); return }
            // the popover's own background is not part of its content view: paint one under it for the PNG
            let bg = SnapshotBackground(frame: v.bounds)
            v.addSubview(bg, positioned: .below, relativeTo: nil)
            defer { bg.removeFromSuperview() }
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(snap)-\(suffix).png"))
        }
        func select(country: String?) {
            ctl.ui["country"] = country ?? ""
            ctl.rebuildCountryPopup()
        }
        var steps: [() -> Void] = [
            { shot("lang") },
            { ctl.selected = "en-GB"; ctl.reloadAll() },
            { shot("lang-en") },
            { ctl.previewField.stringValue = "  Custom preview text  "
              if let vi = ctl.currentVoices.first {
                  err("snapshot preview text: \(ctl.previewText(vi)) | copy: \(ctl.copyCommand(vi))")
                  ctl.openPanel(vi, anchor: ctl.gearButton)
                  err("snapshot panel sample: \(ctl.panelSample.stringValue)")
              } },
            { shot("custom-text"); ctl.popover?.close() },
            { ctl.previewField.stringValue = ""
              if let vi = ctl.currentVoices.first { err("snapshot preview text empty: \(ctl.previewText(vi) == samplePhrase(for: vi.language))") } },
            { ctl.selected = autoKey; ctl.reloadAll() },
            { shot("auto") },
            { select(country: "US"); ctl.reloadAll() },
            { shot("auto-us") },
            { ctl.selected = "en-US"; ctl.reloadAll() },
            { shot("lang-us") },
            { ctl.ui["hideMechanic"] = "0"; ctl.reloadAll() },
            { shot("lang-us-all") },
            { ctl.ui["hideMechanic"] = "1"
              let id = ctl.currentVoices.first(where: { $0.id.hasSuffix("en-US-G") })?.id ?? ctl.currentVoices.first?.id ?? ""
              var st = VoiceSettings(); st.rate = 0.55; st.smoothPauses = true
              ctl.voiceSettings[id] = st; Config.saveVoiceSettings(ctl.voiceSettings)
              ctl.reloadAll() },
            { shot("gear-rows") },
            { let i = ctl.currentVoices.firstIndex(where: { ctl.voiceSettings[$0.id] != nil }) ?? 0
              ctl.voiceTable.scrollRowToVisible(i)
              if let rv = ctl.voiceTable.view(atColumn: 0, row: i, makeIfNecessary: true),
                 let g = rv.subviews.first(where: { ($0 as? NSButton)?.action == #selector(GUIController.rowGearClicked(_:)) }),
                 let vi = ctl.currentVoices[safe: i] { ctl.openPanel(vi, anchor: g) } },
            { panelShot("gear-panel") },
            // risky paths: edits through the controls' actions, then a table reload while the popover is open
            { if let b = ctl.panelChecks["smoothPauses"] { b.state = .off; ctl.panelChecked(b) }
              if let f = ctl.panelFields["volume"] { f.stringValue = "0,7"; ctl.panelFieldEdited(f) }
              if let f = ctl.panelFields["rate"] { f.stringValue = "abc"; ctl.panelFieldEdited(f) }
              if let sl = ctl.panelSliders["postDelay"] { sl.doubleValue = 0.4; ctl.panelSliderMoved(sl) } },
            { panelShot("gear-panel-edited")
              err("snapshot config after edits: \(Config.raw()["voiceSettings"] ?? "none")") },
            { ctl.reloadAll() },
            { panelShot("gear-panel-after-reload") },
            { ctl.langTable.selectRowIndexes(IndexSet(), byExtendingSelection: false)
              ctl.tableViewSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification, object: ctl.langTable))
              _ = ctl.voiceRow(99999); _ = ctl.autoRow(-1); _ = ctl.rowCode(-1)
              err("snapshot after selection -1: selected=\(ctl.selected ?? "nil") row=\(ctl.langTable.selectedRow)") },
            { ctl.panelReset() },
            { panelShot("gear-panel-reset") },
            { ctl.popover?.close() },
            { shot("gear-rows-reset") },
            { exit(0) },
        ]
        func next() {
            guard !steps.isEmpty else { return }
            let s = steps.removeFirst(); s()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { next() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { next() }
    }
    withExtendedLifetime(ctl) { app.run() }
    exit(0)
}

// MARK: - main

let cliArgs = Array(CommandLine.arguments.dropFirst())
if cliArgs.isEmpty && isatty(0) != 0 {
    runGUI()
} else {
    runCLI(cliArgs)
}
