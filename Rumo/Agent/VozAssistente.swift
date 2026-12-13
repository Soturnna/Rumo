import AVFoundation
import Foundation

/// A voz que lê as respostas: a escolhida em Ajustes ou, sem escolha,
/// a melhor voz em português do Brasil instalada no iPhone.
enum VozAssistente {
    static let exemplo = "Oi! É assim que eu leio as respostas. A farmácia ficou com a Maria."
    static let velocidadePadrao = 0.9
    static let faixaVelocidade = 0.6...1.4

    /// Vozes em português instaladas, da melhor qualidade para a mais simples.
    /// Ficam de fora as vozes "engraçadas" e a Voz Pessoal (que pede outra permissão).
    static func vozes() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("pt") }
            .filter { !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice) }
            .sorted { a, b in
                (posto(a), a.language == "pt-BR" ? 0 : 1, a.name) < (posto(b), b.language == "pt-BR" ? 0 : 1, b.name)
            }
    }

    static var escolhida: AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: SettingsKey.agentVoice),
           let voz = AVSpeechSynthesisVoice(identifier: id) {
            return voz
        }
        return vozes().first { $0.language == "pt-BR" } ?? AVSpeechSynthesisVoice(language: "pt-BR")
    }

    static var velocidade: Double {
        let v = UserDefaults.standard.double(forKey: SettingsKey.agentVoiceRate)
        return faixaVelocidade.contains(v) ? v : velocidadePadrao
    }

    static func qualidade(_ v: AVSpeechSynthesisVoice) -> String? {
        switch v.quality {
        case .premium: return "Premium"
        case .enhanced: return "Aprimorada"
        default: return nil
        }
    }

    static func descricao(_ v: AVSpeechSynthesisVoice) -> String {
        let genero: String?
        switch v.gender {
        case .female: genero = "feminina"
        case .male: genero = "masculina"
        default: genero = nil
        }
        let pais = v.language == "pt-BR" ? "Brasil" : (v.language == "pt-PT" ? "Portugal" : v.language)
        return [genero.map { "Voz \($0)" }, pais, qualidade(v)].compactMap { $0 }.joined(separator: " · ")
    }

    private static func posto(_ v: AVSpeechSynthesisVoice) -> Int {
        switch v.quality {
        case .premium: return 0
        case .enhanced: return 1
        default: return 2
        }
    }
}
