import SwiftUI

/// Resumo: quanto cada familiar precisa pagar no mês.
struct SummaryView: View {
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var navegacao: Navegacao

    var body: some View {
        let resumo = store.resumo()
        let pendentes = store.semDono()
        let semDonoCentavos = pendentes.reduce(0) { $0 + $1.valorCentavos }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Resumo")
                        .font(Theme.fonte(.largeTitle, peso: .bold))
                        .foregroundStyle(Theme.texto)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                TrocaDeMes()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Para receber em \(BillCycle.nome(store.mesSelecionado))")
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(Theme.textoSecundario)
                    Text(Fmt.reais(store.totalAReceber()))
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Theme.texto)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(linhaPagos(resumo, semDono: semDonoCentavos))
                        .font(Theme.fonte(.footnote))
                        .foregroundStyle(Theme.textoSecundario)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .vidro(28)

                if !pendentes.isEmpty {
                    Button { navegacao.abrirGastos(cartaoID: pendentes.first?.cartaoID) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.circle.fill")
                            Text("\(pendentes.count) \(pendentes.count == 1 ? "gasto ainda sem dono" : "gastos ainda sem dono"): os valores podem mudar.")
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("Separar").fontWeight(.bold)
                        }
                        .font(Theme.fonte(.footnote, peso: .medium))
                        .foregroundStyle(Theme.alertaTexto)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.alerta.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.alerta.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if store.parentes.isEmpty {
                    Text("Cadastre a família em Ajustes para ver quanto cada um deve.")
                        .font(Theme.fonte(.subheadline))
                        .foregroundStyle(Theme.textoSecundario)
                }

                ForEach(resumo) { item in CartaoPessoa(item: item) }

                if let eu = store.titular {
                    HStack(spacing: 12) {
                        Avatar(familiar: eu, tamanho: 30)
                        Text("Seus próprios gastos").font(Theme.fonte(.subheadline, peso: .medium))
                        Spacer()
                        Text(Fmt.reais(store.totalTitular())).font(Theme.fonte(.headline, peso: .bold))
                    }
                    .foregroundStyle(Theme.texto)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 56)
                    .vidro(22)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func linhaPagos(_ resumo: [ResumoPessoa], semDono: Int) -> String {
        let devem = resumo.filter { $0.totalCentavos != 0 }
        let pagos = devem.filter(\.pago).count
        var partes = ["\(pagos) de \(devem.count) \(devem.count == 1 ? "pessoa já pagou" : "pessoas já pagaram")"]
        if semDono > 0 { partes.append("\(Fmt.reais(semDono)) sem dono") }
        return partes.joined(separator: " · ")
    }
}

/// Quanto uma pessoa deve, por cartão, com "Já me pagou" e "Enviar conta".
struct CartaoPessoa: View {
    @EnvironmentObject private var store: FamilyStore
    var item: ResumoPessoa

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Avatar(familiar: item.familiar, tamanho: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.familiar.nome).font(Theme.fonte(.headline, peso: .semibold))
                    if item.pago {
                        Label("Já pagou", systemImage: "checkmark")
                            .font(Theme.fonte(.footnote, peso: .semibold))
                            .foregroundStyle(Theme.sucesso)
                    } else if !item.porCartao.isEmpty {
                        Text(porCartao)
                            .font(Theme.fonte(.footnote))
                            .foregroundStyle(Theme.textoSecundario)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Text(Fmt.reais(item.totalCentavos))
                    .font(Theme.fonte(.title3, peso: .bold))
                    .strikethrough(item.pago, color: Theme.textoSecundario)
                    .foregroundStyle(item.pago ? Theme.textoSecundario : Theme.texto)
            }

            if item.pago {
                Button { store.desmarcarPago(item.familiar) } label: {
                    Text("Ainda não pagou")
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(Theme.textoSecundario)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.familiar.nome) ainda não pagou")
            } else if item.totalCentavos != 0 {
                HStack(spacing: 8) {
                    BotaoPrincipal(titulo: "Já me pagou") { withAnimation { store.marcarPago(item.familiar) } }
                    ShareLink(item: mensagem) {
                        Label("Enviar conta", systemImage: "square.and.arrow.up")
                            .font(Theme.fonte(.subheadline, peso: .semibold))
                            .foregroundStyle(Theme.texto)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .vidroBotao(25)
                }
            }
        }
        .foregroundStyle(Theme.texto)
        .padding(16)
        .vidro(26)
        .opacity(item.pago ? 0.85 : 1)
    }

    private var porCartao: String {
        store.cartoes.compactMap { c in item.porCartao[c.id].map { "\(store.config(c).apelido) \(Fmt.reais($0))" } }
            .joined(separator: " · ")
    }

    /// Texto para mandar pelo WhatsApp ou outro app.
    private var mensagem: String {
        let mes = BillCycle.nome(store.mesSelecionado)
        var linhas = ["Oi, \(item.familiar.nome)! Sua parte nas faturas de \(mes):"]
        for c in store.cartoes {
            if let v = item.porCartao[c.id] { linhas.append("• \(store.config(c).apelido): \(Fmt.reais(v))") }
        }
        linhas.append("Total: \(Fmt.reais(item.totalCentavos))")
        return linhas.joined(separator: "\n")
    }
}

/// Mês da fatura: "‹ Janeiro ›" num vidro; fora da fatura aberta, um atalho de volta.
struct TrocaDeMes: View {
    @EnvironmentObject private var store: FamilyStore

    var body: some View {
        let aberta = store.mesPadrao()
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                botao("chevron.left", rotulo: "Mês anterior", desloca: -1)
                Text(BillCycle.nome(store.mesSelecionado).capitalized)
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .foregroundStyle(Theme.texto)
                    .frame(minWidth: 96)
                    .contentTransition(.numericText())
                botao("chevron.right", rotulo: "Próximo mês", desloca: 1)
            }
            .padding(.horizontal, 2)
            .vidro(22)

            if store.mesSelecionado != aberta {
                Button { withAnimation(.snappy) { store.mesSelecionado = aberta } } label: {
                    Text(store.mesSelecionado > aberta ? "Prevista · voltar" : "Voltar à aberta")
                        .font(Theme.fonte(.footnote, peso: .semibold))
                        .foregroundStyle(Theme.alertaTexto)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Voltar para a fatura de \(BillCycle.nome(aberta))")
            }
            Spacer(minLength: 0)
        }
    }

    private func botao(_ icone: String, rotulo: String, desloca: Int) -> some View {
        Button {
            withAnimation(.snappy) { store.mesSelecionado = BillCycle.deslocar(store.mesSelecionado, por: desloca) }
        } label: {
            Image(systemName: icone)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.texto)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rotulo)
    }
}
