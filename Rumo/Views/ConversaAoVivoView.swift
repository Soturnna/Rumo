import SwiftUI

/// Conversa ao vivo em tela cheia, como uma ligação com a assistente:
/// fala-se à vontade, ela responde falando e pode ser interrompida.
/// A divisão proposta aparece aqui mesmo, com Confirmar e Mudar.
struct ConversaAoVivoView: View {
    @ObservedObject var conversa: ConversaAoVivo
    @EnvironmentObject private var assistente: AssistantEngine
    @EnvironmentObject private var store: FamilyStore
    @Environment(\.dismiss) private var fechar
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        VStack(spacing: 20) {
            cabecalho
            Spacer(minLength: 8)
            Esfera(estado: conversa.estado, nivel: conversa.nivel, mudo: conversa.mudo, parada: reduzirMovimento)
                .frame(width: 220, height: 220)
                .accessibilityHidden(true)
            VStack(spacing: 10) {
                Text(status)
                    .font(Theme.fonte(.title3, peso: .semibold))
                    .foregroundStyle(Theme.texto)
                    .accessibilityAddTraits(.updatesFrequently)
                if !legenda.isEmpty {
                    Text(legenda)
                        .font(Theme.fonte(.body))
                        .foregroundStyle(Theme.textoSecundario)
                        .multilineTextAlignment(.center)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .animation(.easeOut(duration: 0.2), value: legenda)
                }
            }
            .padding(.horizontal, 12)
            Spacer(minLength: 8)
            if let proposta = assistente.proposta { cartaoProposta(proposta) }
            if let erro = conversa.erro {
                VStack(spacing: 12) {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .font(Theme.fonte(.subheadline, peso: .medium))
                        .foregroundStyle(Theme.alertaTexto)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !conversa.ativa {
                        BotaoVidro(titulo: "Tentar de novo", icone: "arrow.clockwise") { comecar() }
                    }
                }
                .padding(16)
                .vidro(22)
            }
            detalhes
            controles
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background { LiquidBackground() }
        .onAppear(perform: comecar)
        .onDisappear { conversa.encerrar() }
    }

    // MARK: Partes

    private var cabecalho: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(conversa.ativa ? Theme.rosa : Theme.textoSecundario)
                .frame(width: 8, height: 8)
            Text("Ao vivo")
                .font(Theme.fonte(.subheadline, peso: .bold))
                .foregroundStyle(Theme.texto)
            Text("· \(LiveModelChoice.current.label) · voz \(VozLive.escolhida.nome)")
                .font(Theme.fonte(.footnote))
                .foregroundStyle(Theme.textoSecundario)
                .lineLimit(1)
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        switch conversa.estado {
        case .desligada: return conversa.erro == nil ? "Conversa encerrada" : "A conversa parou"
        case .conectando: return "Conectando…"
        case .ouvindo: return conversa.mudo ? "Microfone desligado" : "Pode falar"
        case .falando: return "Falando…"
        }
    }

    /// O que está sendo ouvido agora, ou a última fala da conversa.
    private var legenda: String {
        if !conversa.ouvido.isEmpty { return conversa.ouvido }
        if conversa.estado == .conectando { return "" }
        if conversa.estado == .falando { return "Fale por cima para interromper." }
        guard let ultima = assistente.mensagens.last else { return "" }
        return ultima.texto
    }

    private func cartaoProposta(_ p: Proposta) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Entendi assim")
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
                .textCase(.uppercase)
            if let l = store.lancamento(p.lancamentoID) {
                Text("\(l.descricao) · \(Fmt.reais(l.valorCentavos))")
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .foregroundStyle(Theme.texto)
                    .lineLimit(1)
            }
            ForEach(p.partes, id: \.familiarID) { parte in
                if let f = store.familiar(parte.familiarID) {
                    HStack(spacing: 10) {
                        Avatar(familiar: f, tamanho: 28)
                        Text(f.rotulo).font(Theme.fonte(.body, peso: .semibold))
                        Spacer()
                        Text(Fmt.reais(parte.valorCentavos)).font(Theme.fonte(.body, peso: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(Theme.texto)
                    .accessibilityElement(children: .combine)
                }
            }
            HStack(spacing: 10) {
                BotaoVidro(titulo: "Mudar") { withAnimation { assistente.recusar() } }
                BotaoPrincipal(titulo: "Confirmar", icone: "checkmark") { withAnimation { assistente.confirmar() } }
            }
            .padding(.top, 2)
        }
        .padding(16)
        .vidro(24)
        .transition(.opacity)
    }

    /// O passo a passo da conexão, para mandar a quem estiver ajudando.
    private var detalhes: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 4) {
                ScrollView {
                    Text(conversa.registro.joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.textoSecundario)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 160)
                Button("Copiar") { UIPasteboard.general.string = conversa.registro.joined(separator: "\n") }
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .foregroundStyle(Theme.roxoClaro)
                    .frame(minHeight: 44)
            }
            .padding(.top, 6)
        } label: {
            Text("Detalhes técnicos")
                .font(Theme.fonte(.footnote, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
        }
        .tint(Theme.textoSecundario)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .vidro(18)
    }

    private var controles: some View {
        HStack(spacing: 28) {
            Button { conversa.alternarMudo() } label: {
                Image(systemName: conversa.mudo ? "mic.slash.fill" : "mic.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.texto)
                    .frame(width: 64, height: 64)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .vidroBotao(32, destaque: conversa.mudo)
            .disabled(!conversa.ativa)
            .opacity(conversa.ativa ? 1 : 0.4)
            .accessibilityLabel(conversa.mudo ? "Ligar o microfone" : "Desligar o microfone")

            Button {
                conversa.encerrar()
                fechar()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(Color(hex: "#E11D48")))
                    .shadow(color: Theme.rosa.opacity(0.5), radius: 14, y: 4)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Encerrar a conversa")
        }
        .padding(.bottom, 8)
    }

    private func comecar() {
        guard !conversa.ativa else { return }
        Task { await conversa.iniciar(assistente: assistente, store: store) }
    }
}

/// A "esfera" que mostra o estado: cresce com a voz da pessoa,
/// pulsa enquanto a assistente fala e gira devagar ao conectar.
private struct Esfera: View {
    var estado: ConversaAoVivo.Estado
    var nivel: Double
    var mudo: Bool
    var parada: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: parada)) { contexto in
            let t = contexto.date.timeIntervalSinceReferenceDate
            let escala: Double = {
                switch estado {
                case .ouvindo: return mudo ? 0.85 : 1 + min(nivel, 1) * 0.3
                case .falando: return parada ? 1.05 : 1.04 + 0.06 * sin(t * 5)
                case .conectando: return parada ? 0.9 : 0.9 + 0.03 * sin(t * 2)
                case .desligada: return 0.8
                }
            }()
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: cores + [cores[0]], center: .center,
                                          angle: .degrees(parada ? 0 : t * (estado == .conectando ? 90 : 30))))
                    .blur(radius: 28)
                    .opacity(0.85)
                Circle()
                    .fill(RadialGradient(colors: [Color.white.opacity(0.55), cores[0].opacity(0.85), cores[1].opacity(0.9)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 4, endRadius: 140))
                    .padding(26)
                    .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 1).padding(26))
            }
            .scaleEffect(escala)
            .animation(.easeOut(duration: 0.12), value: nivel)
            .saturation(estado == .desligada || mudo ? 0.2 : 1)
        }
    }

    private var cores: [Color] {
        estado == .falando
            ? [Color(hex: "#38BDF8"), Color(hex: "#7C3AED"), Color(hex: "#A78BFA")]
            : [Color(hex: "#A78BFA"), Color(hex: "#6D28D9"), Color(hex: "#FB7185")]
    }
}
