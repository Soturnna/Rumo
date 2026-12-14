import SwiftUI

/// Início: saldo (ocultável, guardado no cofre), Entrada/Gasto, resumo do mês e agenda.
struct TelaInicio: View {
    let abrir: (AtalhoRumo) -> Void
    let irPara: (DestinoRumo) -> Void

    @EnvironmentObject private var store: RumoStore
    @State private var folha: FolhaInicio?

    enum FolhaInicio: Identifiable {
        case conta, entrada, gasto, agendar, previsao(Previsao), pagar(Fatura)
        var id: String {
            switch self {
            case .conta: return "conta"
            case .entrada: return "entrada"
            case .gasto: return "gasto"
            case .agendar: return "agendar"
            case .previsao(let p): return "p-\(p.id)"
            case .pagar(let f): return "f-\(f.cartaoID)-\(f.ciclo)"
            }
        }
    }

    private var e: EstadoPessoal { store.estado }
    private var oculto: Bool { e.ocultarSaldo }

    var body: some View {
        TelaRolavel {
            topo
            saldo
            if e.contasAtivas.isEmpty {
                primeiraConta
            } else {
                acoes
                ResumoMes(estado: e, oculto: oculto)
                agenda
            }
        }
        .sheet(item: $folha) { f in
            switch f {
            case .conta: EditorConta()
            case .entrada: EditorLancamento(direcao: .entrada, contaPadrao: e.contasAtivas.first?.id)
            case .gasto: EditorLancamento(direcao: .saida, contaPadrao: e.contasAtivas.first?.id)
            case .agendar: EditorPrevisao()
            case .previsao(let p): DetalhePrevisao(previsao: p)
            case .pagar(let fat): PagarFatura(fatura: fat)
            }
        }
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
                Text("Saldo nas contas")
                    .font(.subheadline)
                    .foregroundStyle(RumoCor.secundario)
                Button {
                    store.definirOcultarSaldo(!oculto)
                } label: {
                    Image(systemName: oculto ? "eye.slash" : "eye")
                        .font(.subheadline)
                        .foregroundStyle(RumoCor.secundario)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(oculto ? "Mostrar saldo" : "Ocultar saldo")
                Spacer()
            }
            ValorGrande(centavos: e.saldoTotal, oculto: oculto, tamanho: 50)
            if e.contasAtivas.count > 1 && !oculto {
                Text(e.contasAtivas.map { "\($0.nome) \(Dinheiro.texto(e.saldo(conta: $0.id)))" }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(RumoCor.secundario)
            }
        }
        .padding(.vertical, RumoEspaco.p)
    }

    private var primeiraConta: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Comece pela sua conta")
                .font(.headline).foregroundStyle(RumoCor.texto)
            Text("Cadastre a conta corrente (e a carteira, se usar dinheiro vivo) com o saldo de hoje. A partir daí, cada entrada e cada gasto atualizam o saldo.")
                .font(.subheadline).foregroundStyle(RumoCor.secundario)
            BotaoPilula(titulo: "Cadastrar conta", icone: "plus", estilo: .verde) { folha = .conta }
        }
        .cartaoRumo()
    }

    private var acoes: some View {
        HStack(spacing: 12) {
            BotaoPilula(titulo: "Entrada", icone: "arrow.down.left", estilo: .verde) { folha = .entrada }
            BotaoPilula(titulo: "Gasto", icone: "arrow.up.right", estilo: .escuro) { folha = .gasto }
        }
    }

    private var agenda: some View {
        let hoje = DiaCivil.hoje()
        let previsoes = Array(e.previsoesPendentes.prefix(6))
        let faturas = e.faturasEmAberto(hoje: hoje)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                TituloSecaoRumo(titulo: "Agenda")
                Button { folha = .agendar } label: {
                    Label("Agendar", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RumoCor.destaque)
                        .frame(minHeight: 44)
                }
                .padding(.top, 8)
            }
            if previsoes.isEmpty && faturas.isEmpty {
                Text("Nada agendado. Agende o que você já sabe que vai pagar ou receber.")
                    .font(.subheadline).foregroundStyle(RumoCor.secundario)
                    .cartaoRumo(24)
            } else {
                VStack(spacing: 0) {
                    ForEach(faturas, id: \.self) { f in
                        Button { folha = .pagar(f) } label: {
                            LinhaAgenda(icone: "creditcard",
                                        titulo: "Fatura \(e.cartao(f.cartaoID)?.apelido ?? "")",
                                        detalhe: "vence \(f.vencimento.rotulo(hoje: hoje).lowercased())",
                                        valor: -f.aberto, vencido: f.vencimento < hoje, oculto: oculto)
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                    }
                    ForEach(previsoes) { p in
                        Button { folha = .previsao(p) } label: {
                            LinhaAgenda(icone: p.serieID == nil ? "calendar" : "repeat",
                                        titulo: p.descricao,
                                        detalhe: p.dia.rotulo(hoje: hoje),
                                        valor: p.direcao == .entrada ? p.valor : -p.valor,
                                        vencido: p.dia < hoje, oculto: oculto)
                        }
                        .buttonStyle(.plain)
                        if p.id != previsoes.last?.id { Divider().overlay(RumoCor.bordaOpaca.opacity(0.6)) }
                    }
                }
                .padding(.horizontal, 16)
                .vidroClaro(26)
                if !oculto {
                    Text("Saldo previsto em 30 dias: \(Dinheiro.texto(e.caixaProjetado(ate: hoje.somandoDias(30))))")
                        .font(.footnote).foregroundStyle(RumoCor.secundario)
                }
            }
        }
    }
}

struct LinhaAgenda: View {
    let icone: String
    let titulo: String
    let detalhe: String
    let valor: Int
    let vencido: Bool
    let oculto: Bool

    var body: some View {
        HStack(spacing: 12) {
            IconeLista(icone: icone, cor: vencido ? RumoCor.alerta : RumoCor.destaque,
                       fundo: vencido ? RumoCor.alertaFundo : Color.white.opacity(0.85))
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto).lineLimit(1)
                Text(vencido ? "Vencido · \(detalhe)" : detalhe)
                    .font(.footnote).foregroundStyle(vencido ? RumoCor.alerta : RumoCor.secundario)
            }
            Spacer(minLength: 8)
            Text(oculto ? "R$ ••••" : Dinheiro.texto(valor, sinal: true))
                .font(.body.weight(.medium).monospacedDigit())
                .foregroundStyle(valor > 0 ? RumoCor.destaque : RumoCor.texto)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Resumo do mês: entradas, saídas de caixa e consumo (inclui o cartão por competência).
struct ResumoMes: View {
    let estado: EstadoPessoal
    let oculto: Bool

    var body: some View {
        let c = DiaCivil.hoje().competencia
        let entradas = estado.entradas(em: c)
        let saidas = estado.saidasDeCaixa(em: c)
        let consumo = estado.consumo(em: c)
        VStack(alignment: .leading, spacing: 14) {
            Text("Em \(c.nome)").font(.subheadline).foregroundStyle(.white.opacity(0.92))
            HStack(alignment: .top) {
                bloco("Entrou", entradas)
                bloco("Saiu da conta", saidas)
                bloco("Gastei", consumo)
            }
            Text("\"Gastei\" soma o que você gastou à vista e as parcelas do cartão deste mês. Pagar a fatura não conta de novo.")
                .font(.caption).foregroundStyle(.white.opacity(0.9))
        }
        .padding(RumoEspaco.margem)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [RumoCor.verdeCartaoTopo, RumoCor.verdeCartaoBase],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .shadow(color: RumoCor.verdeCartaoBase.opacity(0.25), radius: 18, y: 10)
    }

    private func bloco(_ titulo: String, _ valor: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.caption).foregroundStyle(.white.opacity(0.9))
            Text(oculto ? "••••" : Dinheiro.texto(valor))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
