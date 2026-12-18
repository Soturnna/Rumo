import SwiftUI

/// Início: saldo (ocultável, guardado no cofre), Entrada/Gasto, resumo do mês e agenda.
struct TelaInicio: View {
    let abrir: (AtalhoRumo) -> Void
    let irPara: (DestinoRumo) -> Void

    @EnvironmentObject private var store: RumoStore
    @State private var folha: FolhaInicio?

    enum FolhaInicio: Identifiable {
        case conta, entrada, gasto, agendar, previsao(Previsao), pagar(Fatura), orcamento, divida(UUID)
        var id: String {
            switch self {
            case .conta: return "conta"
            case .entrada: return "entrada"
            case .gasto: return "gasto"
            case .agendar: return "agendar"
            case .previsao(let p): return "p-\(p.id)"
            case .pagar(let f): return "f-\(f.cartaoID)-\(f.ciclo)"
            case .orcamento: return "orcamento"
            case .divida(let id): return "d-\(id)"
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
                PainelMes(estado: e, oculto: oculto, definirOrcamento: { folha = .orcamento })
                ResumoMetaInicio(estado: e, oculto: oculto)
                CartaoGastosRevisar()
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
            case .orcamento: EditorOrcamento(atual: e.orcamentoMensal)
            case .divida(let id): DetalheDivida(dividaID: id)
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
        // Vencimentos de dívidas pagas por você nos próximos 30 dias (folha não entra: já vem descontada).
        let dividas = e.dividasAtivas.compactMap { d -> VencimentoDivida? in
            let s = e.situacao(d, hoje: hoje)
            guard !d.cobrancaEmFolha, let p = s.parcelaEfetiva, let v = s.proximoVencimento,
                  v <= hoje.somandoDias(30) else { return nil }
            return VencimentoDivida(divida: d, vence: v, parcela: p)
        }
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
            if previsoes.isEmpty && faturas.isEmpty && dividas.isEmpty {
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
                    ForEach(dividas) { item in
                        Button { folha = .divida(item.divida.id) } label: {
                            LinhaAgenda(icone: item.divida.tipo.icone, titulo: "Parcela · \(item.divida.credor)",
                                        detalhe: "vence \(item.vence.rotulo(hoje: hoje).lowercased())",
                                        valor: -item.parcela, vencido: item.vence < hoje, oculto: oculto)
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
                if !oculto { ResumoProjecao(projecao: e.projecao(hoje: hoje), hoje: hoje) }
            }
        }
    }
}

/// "Em 30 dias, depois de faturas, parcelas e agenda": final, menor saldo e quando fica negativo.
struct ResumoProjecao: View {
    let projecao: ProjecaoCaixa
    let hoje: DiaCivil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Em 30 dias, depois de faturas, parcelas e agenda: \(Dinheiro.texto(projecao.saldoFinal))")
                .foregroundStyle(RumoCor.texto)
            if projecao.menorSaldo < projecao.saldoFinal {
                Text("Menor saldo no caminho: \(Dinheiro.texto(projecao.menorSaldo)) em \(projecao.diaMenor.curto)")
                    .foregroundStyle(RumoCor.secundario)
            }
            if let n = projecao.diaNegativo {
                Text(n == hoje ? "O caixa já está negativo hoje." : "O caixa fica negativo em \(n.curto).")
                    .fontWeight(.semibold)
                    .foregroundStyle(RumoCor.erro)
            }
            if projecao.semValor > 0 {
                Text(projecao.semValor == 1 ? "1 dívida vence no período sem valor de parcela (ficou fora da conta)."
                     : "\(projecao.semValor) dívidas vencem no período sem valor de parcela (ficaram fora da conta).")
                    .foregroundStyle(RumoCor.secundario)
            }
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
}

struct VencimentoDivida: Identifiable {
    let divida: Divida
    let vence: DiaCivil
    let parcela: Int
    var id: UUID { divida.id }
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

/// Etapa 09: cartão verde do mês com números conferíveis.
/// Consumo = à vista + parcelas do cartão deste ciclo + juros de dívidas. Pagar fatura ou o principal de dívida não entra.
struct PainelMes: View {
    let estado: EstadoPessoal
    let oculto: Bool
    var definirOrcamento: () -> Void = {}
    @State private var diaEscolhido: DiaCivil?

    var body: some View {
        let hoje = DiaCivil.hoje()
        let r = estado.resumo(hoje.competencia, hoje: hoje)
        let maior = max(r.dias.map(\.total).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Gastei em \(r.competencia.nome)").font(.subheadline).foregroundStyle(.white.opacity(0.92))
                Spacer()
                if r.orcamento == nil {
                    Button("Definir orçamento", action: definirOrcamento)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(RumoCor.destaque)
                        .background(Capsule().fill(.white))
                }
            }
            Text(oculto ? "R$ ••••" : Dinheiro.texto(r.consumo))
                .font(.system(size: 34, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .accessibilityLabel(oculto ? "Valor oculto" : Dinheiro.texto(r.consumo))

            // Uma barra por dia do mês; tocar mostra o que explica a soma.
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(r.dias) { d in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(d.dia == diaEscolhido ? RumoCor.texto : (d.dia > hoje ? Color.white.opacity(0.18) : Color.white.opacity(0.55)))
                        .frame(height: oculto ? 6 : max(4, 60 * CGFloat(d.total) / CGFloat(maior)))
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { diaEscolhido = diaEscolhido == d.dia ? nil : d.dia }
                        .accessibilityElement()
                        .accessibilityLabel("Dia \(d.dia.dia): \(oculto ? "valor oculto" : Dinheiro.texto(d.total))")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { diaEscolhido = d.dia }
                }
            }
            .frame(height: 64, alignment: .bottom)

            if let dia = diaEscolhido {
                let itens = estado.itensDoDia(dia)
                VStack(alignment: .leading, spacing: 4) {
                    Text(dia.rotulo(hoje: hoje)).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    if itens.isEmpty {
                        Text("Nenhum gasto neste dia.").font(.footnote).foregroundStyle(.white.opacity(0.9))
                    }
                    ForEach(Array(itens.enumerated()), id: \.offset) { _, item in
                        HStack {
                            Text((item.cartao ? "💳 " : "") + item.descricao).lineLimit(1)
                            Spacer()
                            Text(oculto ? "••••" : Dinheiro.texto(item.valor)).monospacedDigit()
                        }
                        .font(.footnote).foregroundStyle(.white)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.18)))
            }

            if let pct = r.percentual, let orc = r.orcamento, let resto = r.restante {
                BarraRumo(fracao: Double(min(pct, 100)) / 100, cor: pct > 100 ? RumoCor.erroFundo : RumoCor.texto,
                          trilho: .white.opacity(0.45))
                HStack {
                    Text(oculto ? "\(pct)% do orçamento" : "\(pct)% de \(Dinheiro.texto(orc))")
                        .font(.footnote).foregroundStyle(.white.opacity(0.95))
                    Spacer()
                    Text(resto >= 0 ? (oculto ? "dentro do orçamento" : "\(Dinheiro.texto(resto)) restantes")
                                    : (oculto ? "acima do orçamento" : "\(Dinheiro.texto(-resto)) acima"))
                        .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                }
            }

            HStack(alignment: .top) {
                bloco("Entrou", r.entradas)
                bloco("Saiu da conta", r.saidasCaixa)
                bloco("Previsto", r.previsto)
            }
            Text(detalheConsumo(r))
                .font(.caption).foregroundStyle(.white.opacity(0.9))
        }
        .padding(RumoEspaco.margem)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [RumoCor.verdeCartaoTopo, RumoCor.verdeCartaoBase],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RadialGradient(colors: [RumoCor.brilhoLima.opacity(0.45), .clear],
                                   center: .topTrailing, startRadius: 0, endRadius: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                )
        )
        .shadow(color: RumoCor.verdeCartaoBase.opacity(0.25), radius: 18, y: 10)
    }

    private func detalheConsumo(_ r: ResumoMensal) -> String {
        if oculto { return "Gastos à vista, parcelas do cartão deste mês e juros de dívidas." }
        var partes = ["à vista \(Dinheiro.texto(r.consumoAvista))", "cartão \(Dinheiro.texto(r.consumoCartao))"]
        if r.juros > 0 { partes.append("juros \(Dinheiro.texto(r.juros))") }
        var t = partes.joined(separator: " · ")
        if r.parcelasAnteriores > 0 { t += ". Inclui \(Dinheiro.texto(r.parcelasAnteriores)) de parcelas de compras antigas" }
        return t + ". Pagar a fatura não conta de novo."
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

/// Definir ou remover o orçamento do mês.
struct EditorOrcamento: View {
    @EnvironmentObject private var store: RumoStore
    @State private var texto: String

    init(atual: Int?) { _texto = State(initialValue: atual.map { Dinheiro.campo($0) } ?? "") }

    var body: some View {
        let valor = texto.isEmpty ? nil : Dinheiro.ler(texto)
        FormularioRumo(titulo: "Orçamento do mês", podeSalvar: texto.isEmpty || (valor ?? 0) > 0) {
            store.definirOrcamento(valor)
        } conteudo: {
            Section {
                CampoValor(rotulo: "Orçamento", texto: $texto)
            } footer: {
                Text("Quanto você quer gastar por mês (à vista + cartão + juros). Deixe vazio para ficar sem orçamento.")
            }
        }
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

/// Etapa 14 · Resumo da meta no Início (só aparece com meta criada).
struct ResumoMetaInicio: View {
    let estado: EstadoPessoal
    let oculto: Bool

    var body: some View {
        if let s = estado.situacaoMeta() {
            HStack(spacing: 12) {
                IconeLista(icone: "flag.checkered")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Meta da mudança").font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                    Text(texto(s)).font(.footnote).foregroundStyle(RumoCor.secundario)
                }
                Spacer()
            }
            .padding(14)
            .vidroClaro(22)
            .accessibilityElement(children: .combine)
        }
    }

    private func texto(_ s: SituacaoMeta) -> String {
        if s.atingida { return "Meta completa" }
        let valores = oculto ? "R$ •••• de R$ ••••" : "\(Dinheiro.texto(s.reservado)) de \(Dinheiro.texto(s.total))"
        if let c = s.chegada { return "\(valores) · chega em \(c.curto)" }
        return "\(valores) · sem data no ritmo atual"
    }
}
