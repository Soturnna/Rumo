import SwiftUI

/// Início: saldo ocultável, Entrada/Gasto, cartão verde do mês, próximos compromissos e atalhos.
struct TelaInicio: View {
    let abrir: (AtalhoRumo) -> Void
    let irPara: (DestinoRumo) -> Void

    @State private var ocultarSaldo = false
    @State private var avisoDemo: String?

    var body: some View {
        TelaRolavel {
            topo
            saldo
            acoes
            if Amostras.ativas {
                CartaoGastoMes()
                proximos
                resumoDevoMeta
            } else {
                EstadoVazioRumo(icone: "chart.bar",
                                titulo: "Nenhum lançamento ainda",
                                texto: "O gasto do mês, os compromissos e o resumo de dívidas e da mudança aparecem quando houver lançamentos.")
            }
        }
        .overlay(alignment: .top) { AvisoDemo(texto: $avisoDemo) }
    }

    private var topo: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Olá, Marcos")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RumoCor.texto)
                    .accessibilityAddTraits(.isHeader)
                Text(Amostras.mesAtual)
                    .font(.subheadline)
                    .foregroundStyle(RumoCor.secundario)
            }
            Spacer()
            BotaoRedondo(icone: "doc.text", nome: "Relatório") { abrir(.relatorio) }
            BotaoRedondo(icone: "gearshape", nome: "Ajustes") { abrir(.ajustes) }
        }
        .padding(.top, RumoEspaco.p)
    }

    private var saldo: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Saldo disponível")
                    .font(.subheadline)
                    .foregroundStyle(RumoCor.secundario)
                Button {
                    ocultarSaldo.toggle()
                } label: {
                    Image(systemName: ocultarSaldo ? "eye.slash" : "eye")
                        .font(.subheadline)
                        .foregroundStyle(RumoCor.secundario)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ocultarSaldo ? "Mostrar saldo" : "Ocultar saldo")
                Spacer()
                if Amostras.ativas { SeloExemplo() }
            }
            ValorGrande(centavos: Amostras.ativas ? Amostras.saldo : 0, oculto: ocultarSaldo, tamanho: 50)
            if Amostras.ativas { variacao }
        }
        .padding(.vertical, RumoEspaco.p)
    }

    private var variacao: some View {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
                Text(ocultarSaldo ? "variação oculta" : "+R$ 412,60 neste mês")
                    .font(.footnote.weight(.medium))
            }
            .foregroundStyle(RumoCor.destaque)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(RumoCor.destaqueClaro))
    }

    private var acoes: some View {
        HStack(spacing: 12) {
            BotaoPilula(titulo: "Entrada", icone: "arrow.down.left", estilo: .verde) {
                avisoDemo = "Demonstração: o formulário de entrada chega na Etapa 4."
            }
            BotaoPilula(titulo: "Gasto", icone: "arrow.up.right", estilo: .escuro) {
                avisoDemo = "Demonstração: o formulário de gasto chega na Etapa 4."
            }
        }
        .desligado(!Amostras.ativas)
    }

    private var proximos: some View {
        VStack(alignment: .leading, spacing: 12) {
            TituloSecaoRumo(titulo: "Próximos compromissos", detalhe: "7 dias")
            VStack(spacing: 0) {
                ForEach(Array(Amostras.compromissos.enumerated()), id: \.element.id) { i, c in
                    HStack(spacing: 12) {
                        IconeLista(icone: c.icone)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                            Text(c.detalhe).font(.footnote).foregroundStyle(RumoCor.secundario)
                        }
                        Spacer()
                        Text(ocultarSaldo ? "R$ ••••" : DinheiroDemo.texto(c.valor))
                            .font(.body.weight(.medium).monospacedDigit())
                            .foregroundStyle(RumoCor.texto)
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                    if i < Amostras.compromissos.count - 1 {
                        Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                    }
                }
            }
            .cartaoRumo()
        }
    }

    private var resumoDevoMeta: some View {
        HStack(spacing: 12) {
            Button { irPara(.devo) } label: {
                miniCartao(titulo: "Devo", valor: ocultarSaldo ? "R$ ••••" : DinheiroDemo.texto(Amostras.totalDevido),
                           detalhe: "3 credores", icone: "creditcard.fill")
            }
            .buttonStyle(.plain)
            Button { irPara(.meta) } label: {
                miniCartao(titulo: "Mudança", valor: "8%", detalhe: "dez/2027 no ritmo atual", icone: "flag.checkered")
            }
            .buttonStyle(.plain)
        }
    }

    private func miniCartao(titulo: String, valor: String, detalhe: String, icone: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icone).foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
            Text(titulo).font(.subheadline).foregroundStyle(RumoCor.secundario)
            Text(valor).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(detalhe).font(.caption).foregroundStyle(RumoCor.secundario)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vidroClaro(24)
        .accessibilityElement(children: .combine)
    }
}

/// Cartão verde "Gasto do mês" com barras por dia e orçamento.
struct CartaoGastoMes: View {
    @State private var diaEscolhido: Int?

    var body: some View {
        let fracao = Double(Amostras.gastoMes) / Double(Amostras.orcamentoMes)
        let maior = Amostras.barrasSemana.map { $0.valor }.max() ?? 1
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Gasto em dezembro").font(.subheadline).foregroundStyle(.white.opacity(0.92))
                Spacer()
                Text("Ver detalhes")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .foregroundStyle(RumoCor.destaque)
                    .background(Capsule().fill(.white))
            }
            ValorBranco(centavos: Amostras.gastoMes)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(Amostras.barrasSemana.enumerated()), id: \.offset) { i, b in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(i == Amostras.barrasSemana.count - 1 ? RumoCor.texto : Color.white.opacity(0.45))
                            .frame(height: max(14, 64 * CGFloat(b.valor) / CGFloat(maior)))
                        Text(b.dia).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { diaEscolhido = i }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(b.nome): \(DinheiroDemo.texto(b.valor))")
                    .accessibilityAddTraits(.isButton)
                }
            }
            .frame(height: 90, alignment: .bottom)
            if let d = diaEscolhido {
                Text("\(Amostras.barrasSemana[d].nome.capitalized): \(DinheiroDemo.texto(Amostras.barrasSemana[d].valor)) em exemplo")
                    .font(.footnote).foregroundStyle(.white)
            }
            BarraRumo(fracao: fracao, cor: RumoCor.texto, trilho: .white.opacity(0.45))
            HStack {
                Text("72% de R$ 1.000,00").font(.footnote).foregroundStyle(.white.opacity(0.95))
                Spacer()
                Text("R$ 280,00 restantes").font(.footnote.weight(.semibold)).foregroundStyle(.white)
            }
        }
        .padding(RumoEspaco.margem)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [RumoCor.verdeCartaoTopo, RumoCor.verdeCartaoBase],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RadialGradient(colors: [RumoCor.brilhoLima.opacity(0.55), .clear],
                                   center: .topTrailing, startRadius: 0, endRadius: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                )
        )
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(.white.opacity(0.5), lineWidth: 1))
        .shadow(color: RumoCor.verdeCartaoBase.opacity(0.25), radius: 18, y: 10)
    }
}

/// Valor em branco sobre o cartão verde (centavos mais transparentes).
private struct ValorBranco: View {
    let centavos: Int
    var body: some View {
        let p = DinheiroDemo.partes(centavos)
        (Text("R$ \(p.inteiro)").foregroundStyle(.white)
         + Text(",\(p.centavos)").foregroundStyle(.white.opacity(0.75)))
            .font(.system(size: 34, weight: .semibold).monospacedDigit())
            .accessibilityLabel(DinheiroDemo.texto(centavos))
    }
}

/// Aviso curto no topo explicando que o botão é só demonstração.
struct AvisoDemo: View {
    @Binding var texto: String?

    var body: some View {
        Group {
            if let texto {
                Text(texto)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(RumoCor.texto)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .vidroClaro(20)
                    .padding(.horizontal, RumoEspaco.margem)
                    .transition(.opacity)
                    .task(id: texto) {
                        try? await Task.sleep(nanoseconds: 2_400_000_000)
                        self.texto = nil
                    }
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: texto)
    }
}
