import AVFoundation
import Foundation
import Speech

/// Ouve a voz em português. Por padrão o áudio não sai do iPhone; em Ajustes
/// dá para usar o reconhecimento da Apple pela internet, que erra menos.
/// Envia sozinho quando a pessoa para de falar (o texto fica 1,5 s sem mudar).
@MainActor
final class SpeechInput: ObservableObject {
    @Published private(set) var ouvindo = false
    @Published private(set) var textoParcial = ""
    @Published var erro: String?

    private let reconhecedor = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    private let motor = AVAudioEngine()
    private var pedido: SFSpeechAudioBufferRecognitionRequest?
    private var tarefa: SFSpeechRecognitionTask?
    private var silencio: Task<Void, Never>?
    private var aoTerminar: (@MainActor (String) -> Void)?

    /// Começa a ouvir. `aoTerminar` recebe a frase final (pode ser vazia).
    /// `contexto`: nomes da família e das lojas, para o reconhecedor acertar a grafia.
    func comecar(contexto: [String] = [], aoTerminar: @escaping @MainActor (String) -> Void) async {
        guard !ouvindo else { return }
        erro = nil
        guard await Self.pedirPermissoes() else {
            erro = "Para falar com a assistente, permita o microfone e o reconhecimento de fala em Ajustes do iPhone."
            return
        }
        guard let reconhecedor, reconhecedor.isAvailable else {
            erro = "O reconhecimento de voz não está disponível agora. Use o botão Escrever."
            return
        }
        let peloServidor = UserDefaults.standard.bool(forKey: SettingsKey.voiceServer)
        guard peloServidor || reconhecedor.supportsOnDeviceRecognition else {
            erro = "Este iPhone não reconhece voz sem internet. Ligue \u{201C}Reconhecimento mais preciso\u{201D} em Ajustes › Assistente."
            return
        }

        let sessao = AVAudioSession.sharedInstance()
        do {
            try sessao.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try sessao.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            erro = "Não foi possível usar o microfone."
            return
        }

        let pedido = SFSpeechAudioBufferRecognitionRequest()
        pedido.shouldReportPartialResults = true
        pedido.requiresOnDeviceRecognition = !peloServidor
        pedido.addsPunctuation = false
        pedido.taskHint = .dictation
        // Palavras que o reconhecedor deve preferir: nomes, lojas e comandos.
        pedido.contextualStrings = Array((contexto + Self.comandos).prefix(100))
        self.pedido = pedido
        self.aoTerminar = aoTerminar
        textoParcial = ""

        Self.instalarEscuta(no: motor.inputNode, pedido: pedido)
        motor.prepare()
        do {
            try motor.start()
        } catch {
            motor.inputNode.removeTap(onBus: 0)
            erro = "Não foi possível usar o microfone."
            return
        }
        ouvindo = true
        tarefa = Self.reconhecer(com: reconhecedor, pedido: pedido) { [weak self] texto, final in
            Task { @MainActor in self?.recebeu(texto, final: final) }
        }
        reiniciarContagemDeSilencio(segundos: 6) // tempo para começar a falar
    }

    /// Para de ouvir e entrega o que foi entendido.
    func parar() {
        guard ouvindo else { return }
        ouvindo = false
        silencio?.cancel()
        motor.stop()
        motor.inputNode.removeTap(onBus: 0)
        pedido?.endAudio()
        tarefa?.cancel()
        pedido = nil
        tarefa = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let entrega = aoTerminar
        aoTerminar = nil
        entrega?(textoParcial.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func recebeu(_ texto: String?, final: Bool) {
        guard ouvindo else { return }
        if final {
            if let texto, !texto.isEmpty { textoParcial = texto }
            parar()
            return
        }
        // O reconhecedor repete o mesmo resultado mesmo em silêncio; só uma
        // palavra nova conta como "ainda falando". Sem isso, nunca enviava sozinho.
        guard let texto, texto != textoParcial else { return }
        textoParcial = texto
        reiniciarContagemDeSilencio(segundos: 1.5)
    }

    private static let comandos = ["dividir", "divida", "divide", "metade", "por cento", "reais",
                                   "quanto", "deve", "me deve", "desfazer", "desfaz", "compra", "fatura"]

    private func reiniciarContagemDeSilencio(segundos: Double) {
        silencio?.cancel()
        silencio = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.parar()
        }
    }

    // As funções abaixo rodam fora da fila principal (o áudio chega em outra linha
    // de execução); por isso são `nonisolated` e só falam com a tela via Task.

    nonisolated private static func instalarEscuta(no entrada: AVAudioInputNode, pedido: SFSpeechAudioBufferRecognitionRequest) {
        let formato = entrada.outputFormat(forBus: 0)
        entrada.installTap(onBus: 0, bufferSize: 1024, format: formato) { buffer, _ in
            pedido.append(buffer)
        }
    }

    nonisolated private static func reconhecer(com r: SFSpeechRecognizer,
                                               pedido: SFSpeechAudioBufferRecognitionRequest,
                                               resultado: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        r.recognitionTask(with: pedido) { res, erro in
            resultado(res?.bestTranscription.formattedString, res?.isFinal == true || erro != nil)
        }
    }

    nonisolated private static func pedirPermissoes() async -> Bool {
        let fala = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard fala else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}

/// Lê as respostas em voz alta, com a voz e a velocidade escolhidas em Ajustes.
@MainActor
final class Falador {
    private let sintetizador = AVSpeechSynthesizer()

    func falar(_ texto: String) {
        guard UserDefaults.standard.bool(forKey: SettingsKey.speakAnswers) else { return }
        dizer(texto, voz: VozAssistente.escolhida, velocidade: VozAssistente.velocidade)
    }

    /// Fala sempre (mesmo com a leitura desligada): usado para ouvir um exemplo da voz.
    func dizer(_ texto: String, voz: AVSpeechSynthesisVoice?, velocidade: Double) {
        sintetizador.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: texto)
        u.voice = voz ?? AVSpeechSynthesisVoice(language: "pt-BR")
        u.rate = min(AVSpeechUtteranceMaximumSpeechRate,
                     AVSpeechUtteranceDefaultSpeechRate * Float(velocidade))
        // A escolha feita aqui vale mais que a do Conteúdo Falado do iPhone.
        u.prefersAssistiveTechnologySettings = false
        sintetizador.speak(u)
    }

    func calar() { sintetizador.stopSpeaking(at: .immediate) }
}
