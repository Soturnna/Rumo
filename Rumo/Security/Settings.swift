import SwiftUI

/// Chaves das escolhas guardadas no UserDefaults.
/// Só preferências: nenhum valor em reais, nome de loja ou segredo fica aqui.
enum SettingsKey {
    static let requireAuth = "security.requireAuth"
    static let textSize = "ui.textSize"
    static let speakAnswers = "agent.speakAnswers"
    static let agentModel = "agent.model"
    /// Identificador da voz que lê as respostas (vazio = a melhor em pt-BR).
    static let agentVoice = "agent.voice"
    /// Velocidade da fala, em relação à normal (0,6 a 1,4).
    static let agentVoiceRate = "agent.voiceRate"
    static let anonymizeNames = "agent.anonymizeNames"
    /// Reconhecimento de voz pela internet (Apple), mais preciso que o do aparelho.
    static let voiceServer = "agent.voiceServer"
    /// Modelo e voz da conversa ao vivo (Gemini Live).
    static let liveModel = "agent.liveModel"
    /// A pessoa já leu o aviso do que vai para o Google na conversa ao vivo.
    static let liveAvisoVisto = "agent.liveAvisoVisto"
    static let liveVoice = "agent.liveVoice"
    /// Já há dados de verdade (arquivo importado ou banco conectado): sai do modo de exemplo.
    static let dadosReais = "data.real"
}

enum SettingsDefaults {
    static func register() {
        UserDefaults.standard.register(defaults: [
            SettingsKey.requireAuth: true,
            SettingsKey.textSize: TextSize.medium.rawValue,
            SettingsKey.speakAnswers: true,
            SettingsKey.agentVoiceRate: VozAssistente.velocidadePadrao,
            SettingsKey.anonymizeNames: true
        ])
    }
}

/// "Tamanho da letra" do app. Cada opção vira um tamanho do Dynamic Type,
/// então todos os textos (que usam estilos como .body e .title) crescem juntos.
enum TextSize: Int, CaseIterable, Identifiable {
    case small = 0, medium, large, extraLarge

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .small: return "Pequena"
        case .medium: return "Média"
        case .large: return "Grande"
        case .extraLarge: return "Muito grande"
        }
    }

    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .small: return .medium
        case .medium: return .large
        case .large: return .xxLarge
        case .extraLarge: return .accessibility1
        }
    }

    /// Tamanho da letra "A" no botão de escolha (só ilustrativo).
    var sampleSize: CGFloat { 16 + CGFloat(rawValue) * 6 }
}
