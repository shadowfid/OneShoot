import AppKit
import AVFoundation
import OneShootCore
import Speech

/// Écrit ce qui est dit dans un fichier de son. Tout se passe sur le Mac : la voix n'est envoyée nulle part.
enum Listener {
    enum Failure: LocalizedError {
        case language, stopped, old, refused
        var errorDescription: String? {
            switch self {
            case .language: tr("Cette langue n’est pas proposée par ce Mac.")
            case .stopped: tr("La langue n’a pas été téléchargée.")
            case .refused: tr("Autorisez OneShoot dans Réglages Système > Confidentialité et sécurité > Reconnaissance vocale.")
            case .old: tr("Il faut macOS 26 ou plus récent.")
            }
        }
    }
    static var languages: [(String, String)] { [("fr_FR", tr("Français")), ("en_US", tr("Anglais")), ("es_ES", tr("Espagnol")), ("de_DE", tr("Allemand")), ("it_IT", tr("Italien")), ("pt_PT", tr("Portugais"))] }
    static var available: Bool { if #available(macOS 26, *) { SpeechTranscriber.isAvailable } else { false } }

    static func words(_ url: URL, language: String) async throws -> [Word] {
        guard #available(macOS 26, *) else { throw Failure.old }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { throw Failure.language }
        guard await allowed() else { throw Failure.refused }
        let ear = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [ear]) {
            guard await agrees() else { throw Failure.stopped }
            try await request.downloadAndInstall()
        }
        let file = try AVAudioFile(forReading: url), analyzer = SpeechAnalyzer(modules: [ear])
        async let heard: [Word] = {
            var out: [Word] = []
            for try await r in ear.results {
                for run in r.text.runs {
                    guard let t = run.audioTimeRange else { // une ponctuation seule n'a pas toujours de moment
                        if !out.isEmpty { out[out.count - 1].text += String(r.text[run.range].characters) }
                        continue
                    }
                    out.append(Word(String(r.text[run.range].characters), t.start.seconds, t.end.seconds))
                }
            }
            return out
        }()
        if let end = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
        return try await heard
    }

    /// macOS pose la question la première fois seulement.
    private static func allowed() async -> Bool {
        let now = SFSpeechRecognizer.authorizationStatus()
        guard now == .notDetermined else { return now == .authorized }
        return await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    }

    @MainActor private static func agrees() -> Bool {
        let a = NSAlert()
        a.messageText = tr("Télécharger cette langue ?")
        a.informativeText = tr("macOS doit d’abord la télécharger chez Apple, une seule fois. Ensuite, votre voix est lue sur ce Mac, sans Internet.")
        a.addButton(withTitle: tr("Télécharger")); a.addButton(withTitle: tr("Annuler"))
        return a.runModal() == .alertFirstButtonReturn
    }
}
