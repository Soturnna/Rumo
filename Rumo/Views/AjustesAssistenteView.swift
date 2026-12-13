import AVFoundation
import SwiftUI

/// Ajustes › Assistente: qual modelo de IA usar, a chave do Gemini,
/// a voz que lê as respostas e a velocidade da fala.
struct AjustesAssistenteView: View {
    @EnvironmentObject private var lock: AppLock

    @AppStorage(SettingsKey.agentModel) private var modelo = AgentModelChoice.automatic.rawValue
    @AppStorage(SettingsKey.speakAnswers) private var lerRespostas = true
    @AppStorage(SettingsKey.anonymizeNames) private var esconderNomes = true
    @AppStorage(SettingsKey.agentVoice) private var vozID = ""
    @AppStorage(SettingsKey.agentVoiceRate) private var velocidade = VozAssistente.velocidadePadrao
    @AppStorage(SettingsKey.voiceServer) private var reconhecimentoServidor = false
    @AppStorage(SettingsKey.liveModel) private var modeloAoVivo = LiveModelChoice.gemini4.rawValue
    @AppStorage(SettingsKey.liveVoice) private var vozAoVivo = VozLive.lista[0].nome

    @State private var temChave = GeminiClient.hasKey
    @State private var chave = ""
    @State private var testes: [String: ModelCheck] = [:]
    @State private var testando = false
    @State private var confirmarTirarChave = false
    @State private var aviso: String?
    @State private var vozes: [AVSpeechSynthesisVoice] = []
    @State private var falador = Falador()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                BotaoVoltar(titulo: "Voltar aos ajustes")
                TituloDoisTons(linha1: "Assistente", linha2: "Ajustes")

                if let aviso {
                    Label(aviso, systemImage: "checkmark.circle.fill")
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(Theme.sucesso)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .vidro(18)
                }

                GrupoAjustes(titulo: "Modelo de IA", rodape: rodapeModelo) {
                    linhaModeloLocal
                    ForEach(AgentModelChoice.allCases) { opcao in
                        divisor
                        linhaModelo(opcao)
                    }
                    if temChave {
                        divisor
                        Button { Task { await testarModelos() } } label: {
                            HStack(spacing: 10) {
                                if testando { ProgressView().tint(Theme.roxoClaro) }
                                Text(testando ? "Testando…" : "Testar os modelos agora")
                                    .font(Theme.fonte(.body))
                                    .foregroundStyle(Theme.roxoClaro)
                            }
                            .linhaAjuste()
                        }
                        .buttonStyle(.plain)
                        .disabled(testando)
                    }
                }

                GrupoAjustes(titulo: "Conversa ao vivo",
                             rodape: "Toque na onda (ao lado do microfone) para conversar por voz, como numa ligação. Enquanto a conversa estiver aberta, sua voz, os nomes da família e as compras da fatura vão para o Google. Usa a mesma chave do Gemini.") {
                    ForEach(LiveModelChoice.allCases) { opcao in
                        if opcao != LiveModelChoice.allCases.first { divisor }
                        linhaEscolha(icone: "waveform", titulo: opcao.label, detalhe: opcao.detalhe,
                                     ativa: modeloAoVivo == opcao.rawValue) { modeloAoVivo = opcao.rawValue }
                    }
                    ForEach(VozLive.lista) { voz in
                        divisor
                        linhaEscolha(icone: "person.wave.2", titulo: "Voz \(voz.nome)", detalhe: voz.jeito,
                                     ativa: vozAoVivo == voz.nome) { vozAoVivo = voz.nome }
                    }
                }
                .disabled(!temChave)
                .opacity(temChave ? 1 : 0.45)

                GrupoAjustes(titulo: "Chave do Gemini",
                             rodape: "Crie a chave grátis em aistudio.google.com (Get API key). Ela fica só neste iPhone, no Keychain, e salvar pede o Face ID.") {
                    HStack(spacing: 8) {
                        SecureField(temChave ? "Trocar a chave (já cadastrada)" : "Colar a chave aqui", text: $chave)
                            .font(Theme.fonte(.body))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { Task { await salvarChave() } }
                        if !chave.isEmpty {
                            Button("Salvar") { Task { await salvarChave() } }
                                .font(Theme.fonte(.subheadline, peso: .semibold))
                                .foregroundStyle(Theme.roxoClaro)
                                .frame(minHeight: 44)
                        }
                    }
                    .linhaAjuste()
                    if temChave {
                        divisor
                        Button { confirmarTirarChave = true } label: {
                            Text("Tirar a chave").font(Theme.fonte(.body)).foregroundStyle(Theme.rosa).linhaAjuste()
                        }
                        .buttonStyle(.plain)
                    }
                    divisor
                    Toggle("Esconder nomes ao usar a IA", isOn: Binding(
                        get: { esconderNomes },
                        set: { novo in
                            if novo { esconderNomes = true } else {
                                Task { if await lock.authenticate(reason: "Mostrar nomes para a IA") { esconderNomes = false } }
                            }
                        }))
                        .font(Theme.fonte(.body))
                        .tint(Theme.roxo)
                        .linhaAjuste()
                }

                GrupoAjustes(titulo: "Microfone",
                             rodape: "Desligado, sua fala vira texto no próprio iPhone, sem internet. Ligado, a Apple faz o reconhecimento pela internet: erra bem menos, mas o áudio sai do iPhone.") {
                    Toggle("Reconhecimento mais preciso", isOn: $reconhecimentoServidor)
                        .font(Theme.fonte(.body))
                        .tint(Theme.roxo)
                        .linhaAjuste()
                }

                GrupoAjustes(titulo: "Voz", rodape: rodapeVoz) {
                    Toggle("Ler as respostas em voz alta", isOn: $lerRespostas)
                        .font(Theme.fonte(.body))
                        .tint(Theme.roxo)
                        .linhaAjuste()
                    divisor
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Velocidade").font(Theme.fonte(.body))
                            Spacer()
                            Text(String(format: "%.1f×", velocidade).replacingOccurrences(of: ".", with: ","))
                                .font(Theme.fonte(.subheadline, peso: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textoSecundario)
                        }
                        Slider(value: $velocidade, in: VozAssistente.faixaVelocidade, step: 0.1) {
                            Text("Velocidade da fala")
                        } minimumValueLabel: {
                            Image(systemName: "tortoise.fill").foregroundStyle(Theme.textoSecundario)
                        } maximumValueLabel: {
                            Image(systemName: "hare.fill").foregroundStyle(Theme.textoSecundario)
                        } onEditingChanged: { mexendo in
                            if !mexendo { ouvir(vozSelecionada) }
                        }
                        .tint(Theme.roxo)
                    }
                    .padding(.vertical, 10)
                    ForEach(vozes, id: \.identifier) { voz in
                        divisor
                        linhaVoz(voz)
                    }
                    if vozes.isEmpty {
                        divisor
                        Text("Nenhuma voz em português instalada. Baixe uma em Ajustes do iPhone › Acessibilidade › Conteúdo Falado › Vozes.")
                            .font(Theme.fonte(.subheadline))
                            .foregroundStyle(Theme.textoSecundario)
                            .padding(.vertical, 12)
                    }
                }
            }
            .foregroundStyle(Theme.texto)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            vozes = VozAssistente.vozes()
            temChave = GeminiClient.hasKey
        }
        .onDisappear { falador.calar() }
        .confirmationDialog("Tirar a chave do Gemini?", isPresented: $confirmarTirarChave, titleVisibility: .visible) {
            Button("Tirar a chave", role: .destructive) { Task { await tirarChave() } }
        } message: {
            Text("A assistente continua entendendo os pedidos comuns no próprio iPhone.")
        }
    }

    // MARK: Modelo

    private var rodapeModelo: String {
        temChave
            ? "A assistente tenta entender no próprio iPhone primeiro. O Gemini só é chamado quando ela não entende a frase, e recebe as lojas e os valores do mês, com os nomes trocados por códigos."
            : "Sem a chave do Gemini, a assistente entende os pedidos mais comuns no próprio iPhone, sem internet. Cadastre a chave abaixo para escolher um modelo."
    }

    private var linhaModeloLocal: some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone").foregroundStyle(Theme.azul).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text("No iPhone").font(Theme.fonte(.body))
                Text("Sempre ativo: pedidos comuns, sem internet")
                    .font(Theme.fonte(.caption))
                    .foregroundStyle(Theme.textoSecundario)
            }
            Spacer()
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.azul)
        }
        .padding(.vertical, 8)
        .linhaAjuste()
        .accessibilityElement(children: .combine)
    }

    private func linhaModelo(_ opcao: AgentModelChoice) -> some View {
        let ativo = modelo == opcao.rawValue
        let teste = testes[opcao.rawValue]
        return Button { modelo = opcao.rawValue } label: {
            HStack(spacing: 12) {
                Image(systemName: opcao == .automatic ? "wand.and.stars" : "sparkle")
                    .foregroundStyle(Theme.roxo)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(opcao.label).font(Theme.fonte(.body))
                    Text(opcao.detalhe)
                        .font(Theme.fonte(.caption))
                        .foregroundStyle(Theme.textoSecundario)
                        .fixedSize(horizontal: false, vertical: true)
                    if let teste {
                        Label(teste.detail, systemImage: teste.ok ? "checkmark.circle" : "xmark.circle")
                            .font(Theme.fonte(.caption, peso: .semibold))
                            .foregroundStyle(teste.ok ? Theme.sucesso : Theme.alertaTexto)
                    }
                }
                Spacer(minLength: 8)
                if ativo { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.roxoClaro) }
            }
            .padding(.vertical, 8)
            .linhaAjuste()
        }
        .buttonStyle(.plain)
        .disabled(!temChave)
        .opacity(temChave ? 1 : 0.45)
        .accessibilityAddTraits(ativo ? .isSelected : [])
    }

    private func testarModelos() async {
        testando = true
        defer { testando = false }
        testes = [:]
        let cliente = GeminiClient()
        for m in GeminiClient.allModels {
            testes[m] = await cliente.check(m)
        }
        // "Automático" funciona se algum dos modelos responder.
        let algum = testes.values.contains(where: \.ok)
        testes[AgentModelChoice.automatic.rawValue] = ModelCheck(model: AgentModelChoice.automatic.rawValue, ok: algum,
                                                                 detail: algum ? "Funcionando" : "Nenhum modelo respondeu")
    }

    private func salvarChave() async {
        let nova = chave.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nova.isEmpty, nova.count < 200 else { return }
        fecharTeclado()
        guard await lock.authenticate(reason: "Salvar a chave do Gemini") else { return }
        do {
            try KeychainStore.save(nova, for: .geminiApiKey)
            chave = ""
            temChave = true
            testes = [:]
            aviso = "Chave do Gemini salva."
        } catch {
            aviso = "Não foi possível salvar a chave."
        }
    }

    private func tirarChave() async {
        guard await lock.authenticate(reason: "Tirar a chave do Gemini") else { return }
        KeychainStore.delete(.geminiApiKey)
        temChave = false
        testes = [:]
        aviso = "Chave do Gemini tirada."
    }

    // MARK: Voz

    private var vozSelecionada: AVSpeechSynthesisVoice? {
        vozes.first { $0.identifier == vozID } ?? VozAssistente.escolhida
    }

    private var rodapeVoz: String {
        "Toque numa voz para ouvir e escolher. Vozes melhores (Aprimorada ou Premium) podem ser baixadas em Ajustes do iPhone › Acessibilidade › Conteúdo Falado › Vozes › Português (Brasil)."
    }

    private func linhaVoz(_ voz: AVSpeechSynthesisVoice) -> some View {
        let ativa = voz.identifier == vozSelecionada?.identifier
        return Button {
            vozID = voz.identifier
            ouvir(voz)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "waveform").foregroundStyle(Theme.roxo).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(voz.name).font(Theme.fonte(.body))
                    Text(VozAssistente.descricao(voz))
                        .font(Theme.fonte(.caption))
                        .foregroundStyle(Theme.textoSecundario)
                }
                Spacer()
                if ativa { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.roxoClaro) }
            }
            .padding(.vertical, 6)
            .linhaAjuste()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(voz.name), \(VozAssistente.descricao(voz))")
        .accessibilityHint("Toque para ouvir e escolher")
        .accessibilityAddTraits(ativa ? .isSelected : [])
    }

    private func ouvir(_ voz: AVSpeechSynthesisVoice?) {
        falador.dizer(VozAssistente.exemplo, voz: voz, velocidade: velocidade)
    }

    /// Linha que se escolhe com um toque (modelo ou voz da conversa ao vivo).
    private func linhaEscolha(icone: String, titulo: String, detalhe: String, ativa: Bool,
                              acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 12) {
                Image(systemName: icone).foregroundStyle(Theme.roxo).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(Theme.fonte(.body))
                    Text(detalhe)
                        .font(Theme.fonte(.caption))
                        .foregroundStyle(Theme.textoSecundario)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if ativa { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.roxoClaro) }
            }
            .padding(.vertical, 6)
            .linhaAjuste()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(ativa ? .isSelected : [])
    }

    private var divisor: some View {
        Divider().overlay(Color.white.opacity(0.08))
    }
}
