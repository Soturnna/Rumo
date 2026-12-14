import SwiftUI

/// Assistente: conversa, microfone e proposta com Confirmar. Nada é enviado nem gravado.
struct TelaAssistente: View {
    @State private var texto = ""
    @State private var aviso: String?

    var body: some View {
        TelaRolavel {
                CabecalhoRumo(titulo: "Assistente", subtitulo: "Pergunte ou peça um lançamento") {
                    if Amostras.ativas { SeloExemplo() }
                }
                .padding(.top, RumoEspaco.p)

                if Amostras.ativas {
                    conversaExemplo
                } else {
                    EstadoVazioRumo(icone: "sparkles",
                                    titulo: "Assistente desligado por enquanto",
                                    texto: "Ele passa a responder e a propor lançamentos depois que o app tiver lançamentos, dívidas e meta.")
                }
        }
        // A caixa de texto fica numa faixa própria acima da barra de abas:
        // o conteúdo rola por baixo dela e nada fica encoberto.
        .safeAreaInset(edge: .bottom, spacing: 0) { barraDigitar.desligado(!Amostras.ativas) }
        .overlay(alignment: .top) { AvisoDemo(texto: $aviso) }
    }

    @ViewBuilder
    private var conversaExemplo: some View {

                ForEach(Amostras.conversa) { m in
                    BalaoMensagem(mensagem: m)
                }

                proposta

                VStack(alignment: .leading, spacing: 8) {
                    Text("Experimente perguntar").font(.footnote).foregroundStyle(RumoCor.secundario)
                    ForEach(["Quanto gastei com delivery?", "Quanto ainda devo?", "Quando consigo me mudar?"], id: \.self) { s in
                        Button { aviso = "Demonstração: o assistente responde a partir da Etapa 17." } label: {
                            Text(s).font(.subheadline).foregroundStyle(RumoCor.texto)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .vidroClaro(22)
                        }
                        .buttonStyle(.plain)
                    }
                }
    }

    private var proposta: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock").foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                Text("Proposta: gasto planejado").font(.headline).foregroundStyle(RumoCor.texto)
            }
            linha("Data", "26/12/2026")
            linha("Valor", "R$ 200,00")
            linha("Descrição", "Presente")
            linha("Efeito", "não muda o saldo de hoje")
            HStack(spacing: 10) {
                BotaoPilula(titulo: "Cancelar", estilo: .vidro) { aviso = "Demonstração: proposta descartada." }
                BotaoPilula(titulo: "Confirmar", icone: "checkmark", estilo: .verde) {
                    aviso = "Demonstração: nada foi salvo."
                }
            }
        }
        .cartaoRumo(26)
    }

    private func linha(_ rotulo: String, _ valor: String) -> some View {
        HStack {
            Text(rotulo).foregroundStyle(RumoCor.secundario)
            Spacer()
            Text(valor).fontWeight(.medium).foregroundStyle(RumoCor.texto)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private var barraDigitar: some View {
        HStack(spacing: 10) {
            TextField("Escreva um pedido", text: $texto)
                .foregroundStyle(RumoCor.texto)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .vidroClaro(26)
            Button { aviso = "Demonstração: o microfone não é usado nesta etapa." } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(RumoCor.destaque))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Falar (demonstração)")
            Button { aviso = "Demonstração: nada foi enviado."; texto = "" } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(RumoCor.texto))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Enviar (demonstração)")
        }
        .padding(.horizontal, RumoEspaco.margem)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(FaixaFosca())
    }
}

/// Faixa fosca atrás da caixa de texto, que se dissolve para cima.
private struct FaixaFosca: View {
    @Environment(\.accessibilityReduceTransparency) private var semTransparencia

    var body: some View {
        Group {
            if semTransparencia {
                RumoCor.fundo
            } else {
                Rectangle().fill(.ultraThinMaterial)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                 .init(color: .black, location: 0.35)],
                                         startPoint: .top, endPoint: .bottom))
            }
        }
    }
}

struct BalaoMensagem: View {
    let mensagem: Amostras.Mensagem

    var body: some View {
        HStack {
            if mensagem.minha { Spacer(minLength: 48) }
            Text(mensagem.texto)
                .font(.body)
                .foregroundStyle(mensagem.minha ? .white : RumoCor.texto)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background {
                    if mensagem.minha {
                        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(RumoCor.destaque)
                    }
                }
                .modifier(VidroMensagem(ativo: !mensagem.minha))
            if !mensagem.minha { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((mensagem.minha ? "Você: " : "Assistente: ") + mensagem.texto)
    }
}

private struct VidroMensagem: ViewModifier {
    let ativo: Bool
    func body(content: Content) -> some View {
        if ativo { content.vidroClaro(22) } else { content }
    }
}
