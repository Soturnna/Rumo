import PhotosUI
import SwiftUI

/// Assistente: falar, escrever ou mandar prints da fatura. Toda proposta aparece
/// num cartão "Entendi assim… Está certo?" e só é aplicada no "Confirmar".
struct AssistantView: View {
    @EnvironmentObject private var assistente: AssistantEngine
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var navegacao: Navegacao
    @StateObject private var voz = SpeechInput()
    @StateObject private var conversa = ConversaAoVivo()
    @AppStorage(SettingsKey.liveAvisoVisto) private var avisoVisto = false
    @State private var aoVivoAberto = false
    @State private var mostrarAvisoAoVivo = false
    @State private var semChaveAoVivo = false
    @State private var escolhendoPrints = false
    @State private var prints: [PhotosPickerItem] = []

    @State private var texto = ""
    @State private var dicasDispensadas: Set<String> = []
    @FocusState private var campoAtivo: Bool

    private let exemplos = [
        "Divida o mercado entre João e Maria",
        "A farmácia é da Maria",
        "Quanto o João me deve?"
    ]

    private var sugestao: Sugestao? {
        guard assistente.proposta == nil, assistente.escolha == nil else { return nil }
        return store.sugestoes().first { !dicasDispensadas.contains($0.id) }
    }

    var body: some View {
        ScrollViewReader { rolagem in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TituloDoisTons(linha1: "Assistente", linha2: "Fale ou escreva do seu jeito")
                        .padding(.bottom, 6)

                    if let sugestao { CartaoSugestao(sugestao: sugestao) { dicasDispensadas.insert(sugestao.id) } }

                    ForEach(assistente.mensagens) { m in
                        Balao(mensagem: m)
                    }

                    if assistente.mensagens.count <= 1 { listaExemplos }
                    if let escolha = assistente.escolha { cartaoEscolha(escolha) }
                    if let proposta = assistente.proposta { cartaoProposta(proposta) }
                    if assistente.pensando {
                        HStack(spacing: 8) {
                            ProgressView().tint(Theme.textoSecundario)
                            Text("Pensando…").font(Theme.fonte(.subheadline))
                        }
                        .foregroundStyle(Theme.textoSecundario)
                    }
                    Color.clear.frame(height: 1).id("fim")
                }
                .foregroundStyle(Theme.texto)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: assistente.mensagens.count) { _, _ in
                withAnimation { rolagem.scrollTo("fim", anchor: .bottom) }
            }
            .onChange(of: assistente.proposta) { _, _ in
                withAnimation { rolagem.scrollTo("fim", anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { compositor }
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .photosPicker(isPresented: $escolhendoPrints, selection: $prints,
                      maxSelectionCount: LeitorPrints.limitePrints, selectionBehavior: .ordered, matching: .images)
        .onChange(of: prints) { _, itens in
            guard !itens.isEmpty else { return }
            prints = []
            assistente.dizer(itens.count == 1
                ? "Recebi o print. Vou ler as compras para você conferir antes de pôr na fatura."
                : "Recebi \(itens.count) prints. Vou ler as compras para você conferir antes de pôr na fatura.")
            navegacao.printsRecebidos = itens
            navegacao.mostrarImportar = true
        }
        .onDisappear {
            voz.parar()
            assistente.calar()
        }
        .fullScreenCover(isPresented: $aoVivoAberto) {
            ConversaAoVivoView(conversa: conversa)
                .environmentObject(assistente)
                .environmentObject(store)
        }
        .confirmationDialog("Conversa ao vivo", isPresented: $mostrarAvisoAoVivo, titleVisibility: .visible) {
            Button("Conversar") {
                avisoVisto = true
                aoVivoAberto = true
            }
        } message: {
            Text("Enquanto a conversa estiver aberta, sua voz, os nomes da família e as compras da fatura vão para o Google (Gemini) para ele entender e responder. Nada é guardado na conta do Google pelo app, e nenhuma divisão muda sem o seu sim.")
        }
    }

    private func abrirAoVivo() {
        voz.parar()
        assistente.calar()
        campoAtivo = false
        guard GeminiClient.hasKey else {
            semChaveAoVivo = true
            return
        }
        semChaveAoVivo = false
        if avisoVisto { aoVivoAberto = true } else { mostrarAvisoAoVivo = true }
    }

    // MARK: Exemplos

    private var listaExemplos: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Experimente")
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
                .textCase(.uppercase)
            Button(action: abrirAoVivo) {
                Label("Conversar ao vivo, por voz", systemImage: "waveform")
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .foregroundStyle(Theme.roxoClaro)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40, alignment: .leading)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .vidroBotao(20)
            ForEach(exemplos, id: \.self) { frase in
                Button { Task { await assistente.enviar(frase) } } label: {
                    Text(frase)
                        .font(Theme.fonte(.subheadline))
                        .foregroundStyle(Theme.texto)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40, alignment: .leading)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .vidroBotao(20)
            }
            Button { escolhendoPrints = true } label: {
                Label("Mandar prints da fatura (Inter)", systemImage: "photo.on.rectangle")
                    .font(Theme.fonte(.subheadline))
                    .foregroundStyle(Theme.roxoClaro)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40, alignment: .leading)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .vidroBotao(20)
        }
        .padding(.top, 4)
    }

    // MARK: Cartões

    private func cartaoEscolha(_ e: Escolha) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Qual destas?")
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
            ForEach(e.candidatos) { l in
                Button { assistente.escolher(l) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.descricao).font(Theme.fonte(.body, peso: .semibold)).lineLimit(1)
                            Text(Fmt.data(l.data)).font(Theme.fonte(.footnote))
                                .foregroundStyle(Theme.textoSecundario)
                        }
                        Spacer(minLength: 8)
                        Text(Fmt.reais(l.valorCentavos)).font(Theme.fonte(.body, peso: .semibold)).monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textoSecundario)
                    }
                    .foregroundStyle(Theme.texto)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(l.descricao), \(Fmt.data(l.data)), \(Fmt.reais(l.valorCentavos))")
                Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 16)
            }
            Button { assistente.recusar() } label: {
                Text("Nenhuma destas")
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .foregroundStyle(Theme.roxoClaro)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .vidro(22)
    }

    private func cartaoProposta(_ p: Proposta) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Entendi assim")
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
                .textCase(.uppercase)
            ForEach(p.partes, id: \.familiarID) { parte in
                if let f = store.familiar(parte.familiarID) {
                    HStack(spacing: 10) {
                        Avatar(familiar: f, tamanho: 30)
                        Text(f.rotulo).font(Theme.fonte(.body, peso: .semibold))
                        Spacer()
                        Text(Fmt.reais(parte.valorCentavos)).font(Theme.fonte(.body, peso: .semibold)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            HStack(spacing: 10) {
                BotaoVidro(titulo: "Mudar") { withAnimation { assistente.recusar() } }
                BotaoPrincipal(titulo: "Confirmar", icone: "checkmark") { withAnimation { assistente.confirmar() } }
            }
            .padding(.top, 4)
        }
        .padding(16)
        .vidro(24)
    }

    // MARK: Falar ou escrever

    private var compositor: some View {
        VStack(spacing: 8) {
            if semChaveAoVivo {
                Label("Para conversar ao vivo, cadastre a chave do Gemini em Ajustes › Assistente.", systemImage: "key")
                    .font(Theme.fonte(.footnote, peso: .medium))
                    .foregroundStyle(Theme.alertaTexto)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let erro = voz.erro {
                Label(erro, systemImage: "exclamationmark.triangle")
                    .font(Theme.fonte(.footnote, peso: .medium))
                    .foregroundStyle(Theme.alertaTexto)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if voz.ouvindo {
                Text(voz.textoParcial.isEmpty ? "Ouvindo… toque no botão para terminar" : voz.textoParcial)
                    .font(Theme.fonte(.subheadline))
                    .foregroundStyle(voz.textoParcial.isEmpty ? Theme.textoSecundario : Theme.texto)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button { escolhendoPrints = true } label: {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.texto)
                        .frame(width: 46, height: 46)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .vidroBotao(23)
                .accessibilityLabel("Mandar prints da fatura")
                HStack(alignment: .bottom, spacing: 6) {
                    TextField("Escreva aqui…", text: $texto, axis: .vertical)
                        .lineLimit(1...4)
                        .font(Theme.fonte(.body))
                        .foregroundStyle(Theme.texto)
                        .tint(Theme.roxo)
                        .focused($campoAtivo)
                        .submitLabel(.send)
                        .onSubmit(enviarTexto)
                        .padding(.vertical, 12)
                        .padding(.leading, 16)
                    if !textoLimpo.isEmpty {
                        Button(action: enviarTexto) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Theme.principalTexto)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Theme.principalFundo))
                                .frame(width: 44, height: 46)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Enviar")
                    } else {
                        Color.clear.frame(width: 10, height: 1)
                    }
                }
                .frame(minHeight: 46)
                .vidro(23)

                if !voz.ouvindo && textoLimpo.isEmpty {
                    Button(action: abrirAoVivo) {
                        Image(systemName: "waveform")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.texto)
                            .frame(width: 46, height: 46)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .vidroBotao(23)
                    .accessibilityLabel("Conversa ao vivo")
                    .accessibilityHint("Abre uma conversa por voz, como uma ligação")
                }
                BotaoMicrofone(ouvindo: voz.ouvindo, acao: alternarVoz)
                    .disabled(assistente.pensando)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private var textoLimpo: String { texto.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func alternarVoz() {
        if voz.ouvindo {
            voz.parar()
            return
        }
        campoAtivo = false
        assistente.calar()
        semChaveAoVivo = false
        let contexto = store.familiares.map(\.nome) + store.cartoes.map { store.config($0).apelido } + ["Nubank", "Inter"]
            + store.lancamentos().prefix(60).map(\.descricao)
        Task {
            await voz.comecar(contexto: contexto.uniqued()) { frase in
                if frase.isEmpty {
                    voz.erro = "Não ouvi nada. Toque no microfone e fale perto do iPhone."
                } else {
                    Task { await assistente.enviar(frase) }
                }
            }
        }
    }

    private func enviarTexto() {
        let frase = textoLimpo
        guard !frase.isEmpty else { return }
        texto = ""
        campoAtivo = false
        Task { await assistente.enviar(frase) }
    }
}

/// Microfone redondo com brilho roxo; vira "parar" enquanto ouve.
private struct BotaoMicrofone: View {
    var ouvindo: Bool
    var acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Image(systemName: ouvindo ? "stop.fill" : "mic.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(
                    Circle().fill(
                        LinearGradient(colors: ouvindo ? [Theme.rosa, Color(hex: "#E11D48")] : [Theme.roxo, Color(hex: "#7C3AED")],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                )
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                .shadow(color: (ouvindo ? Theme.rosa : Theme.roxo).opacity(0.55), radius: 14, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ouvindo ? "Parar de ouvir" : "Falar")
    }
}

/// Balão da conversa: assistente à esquerda (vidro), a pessoa à direita (roxo).
private struct Balao: View {
    var mensagem: MensagemChat

    var body: some View {
        HStack {
            if !mensagem.daAssistente { Spacer(minLength: 48) }
            Text(mensagem.texto)
                .font(Theme.fonte(.body))
                .foregroundStyle(Theme.texto)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background {
                    if !mensagem.daAssistente {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: "#7C3AED"), Color(hex: "#6D28D9")],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .modifier(VidroSe(ativo: mensagem.daAssistente))
            if mensagem.daAssistente { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((mensagem.daAssistente ? "Assistente: " : "Você: ") + mensagem.texto)
    }
}

private struct VidroSe: ViewModifier {
    var ativo: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if ativo { content.vidro(20) } else { content }
    }
}

/// "Farmácia São Bento costuma ser da Maria. Colocar para ela?"
private struct CartaoSugestao: View {
    @EnvironmentObject private var assistente: AssistantEngine
    var sugestao: Sugestao
    var dispensar: () -> Void

    var body: some View {
        let nome = sugestao.familiar.ehTitular ? "sua" : "da \(sugestao.familiar.nome)"
        VStack(alignment: .leading, spacing: 10) {
            Label("Dica", systemImage: "lightbulb.fill")
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.alerta)
            Text("\(sugestao.lancamento.descricao) (\(Fmt.reais(sugestao.lancamento.valorCentavos))) costuma ser \(nome): foi assim \(sugestao.vezes) vezes.")
                .font(Theme.fonte(.subheadline))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                BotaoVidro(titulo: "Agora não") { withAnimation { dispensar() } }
                BotaoPrincipal(titulo: sugestao.familiar.ehTitular ? "É minha" : "É \(nome)") {
                    withAnimation { assistente.aceitar(sugestao) }
                }
            }
        }
        .foregroundStyle(Theme.texto)
        .padding(16)
        .vidro(24)
    }
}
