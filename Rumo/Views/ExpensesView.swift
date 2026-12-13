import SwiftUI

/// Gastos de um cartão, com "De quem é?" em um toque.
struct ExpensesView: View {
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var navegacao: Navegacao

    private var cartaoAtual: Cartao? {
        store.cartoes.first { $0.id == navegacao.cartaoID } ?? store.cartoes.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let cartao = cartaoAtual {
                    if store.cartoes.count > 1 {
                        Segmentos(opcoes: store.cartoes.map { (id: $0.id, titulo: store.config($0).apelido) },
                                  selecao: Binding(get: { cartao.id }, set: { navegacao.cartaoID = $0 }))
                    }
                    TrocaDeMes()
                    cabecalho(cartao)

                    let todos = store.lancamentos(cartaoID: cartao.id)
                    let pendentes = store.semDono(cartaoID: cartao.id)
                    let separados = todos.filter { store.divisao(de: $0.id) != nil }
                    let sugestoes = Dictionary(store.sugestoes().map { ($0.lancamento.id, $0) }, uniquingKeysWith: { a, _ in a })

                    if todos.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Nenhuma compra nesta fatura.")
                                .font(Theme.fonte(.subheadline))
                                .foregroundStyle(Theme.textoSecundario)
                            BotaoVidro(titulo: "Importar fatura", icone: "square.and.arrow.down") { navegacao.mostrarImportar = true }
                        }
                    }

                    if !pendentes.isEmpty {
                        Text("Sem dono")
                            .font(Theme.fonte(.footnote, peso: .semibold))
                            .foregroundStyle(Theme.textoSecundario)
                            .padding(.top, 4)
                        ForEach(pendentes) { l in
                            LinhaGasto(lancamento: l, sugestao: sugestoes[l.id])
                        }
                    }

                    if !separados.isEmpty {
                        Text("Já separados")
                            .font(Theme.fonte(.footnote, peso: .semibold))
                            .foregroundStyle(Theme.textoSecundario)
                            .padding(.top, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(separados.enumerated()), id: \.element.id) { i, l in
                                LinhaSeparada(lancamento: l)
                                if i < separados.count - 1 { Divider().overlay(Color.white.opacity(0.08)) }
                            }
                        }
                        .padding(.horizontal, 16)
                        .vidro(22)
                    }
                } else {
                    TituloDoisTons(linha1: "Gastos", linha2: "Nenhum cartão ainda")
                    BotaoPrincipal(titulo: "Importar fatura", icone: "square.and.arrow.down") { navegacao.mostrarImportar = true }
                    LinhaAtualizacao()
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

    private func cabecalho(_ cartao: Cartao) -> some View {
        let todos = store.lancamentos(cartaoID: cartao.id)
        let pendentes = store.semDono(cartaoID: cartao.id).count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(BillCycle.nome(store.mesSelecionado).capitalized) · \(todos.count) \(todos.count == 1 ? "compra" : "compras")")
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(Theme.textoSecundario)
                    Text(Fmt.reais(store.totalFatura(cartaoID: cartao.id)))
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Theme.texto)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    MenuVencimento(cartao: cartao)
                    Text(pendentes == 0 ? "Tudo separado" : "\(pendentes) sem dono")
                        .font(Theme.fonte(.footnote, peso: .bold))
                        .foregroundStyle(pendentes == 0 ? Theme.sucesso : Theme.roxoClaro)
                }
            }
            BarraProgresso(feitos: todos.count - pendentes, total: todos.count)
        }
        .accessibilityElement(children: .contain)
    }
}

/// "Vence 5 de jan." — toque para escolher o dia de vencimento do cartão.
struct MenuVencimento: View {
    @EnvironmentObject private var store: FamilyStore
    let cartao: Cartao

    var body: some View {
        let vence = store.vencimento(cartaoID: cartao.id)
        Menu {
            Picker("Vence no dia", selection: Binding(
                get: { store.config(cartao).diaVencimento },
                set: { novo in
                    var c = store.config(cartao)
                    c.diaVencimento = novo
                    store.salvarConfig(c, para: cartao)
                })) {
                Text(cartao.diaVencimentoBanco.map { "Automático (dia \($0))" } ?? "Automático").tag(Int?.none)
                ForEach(1...31, id: \.self) { d in Text("Dia \(d)").tag(Int?.some(d)) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                Text(vence.map { "Vence \(Fmt.data($0))" } ?? "Definir vencimento")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(Theme.fonte(.footnote, peso: .semibold))
            .foregroundStyle(Theme.roxoClaro)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
            .background(Capsule().fill(Theme.roxo.opacity(0.18)))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(vence.map { "Vence \(Fmt.data($0)). Mudar o dia de vencimento" } ?? "Definir o dia de vencimento")
    }
}

/// Um gasto sem dono: nome, data, valor e as pessoas em um toque.
struct LinhaGasto: View {
    @EnvironmentObject private var store: FamilyStore
    var lancamento: Lancamento
    var sugestao: Sugestao? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lancamento.descricao)
                        .font(Theme.fonte(.headline, peso: .semibold))
                    Text([Fmt.data(lancamento.data), lancamento.textoParcela].compactMap { $0 }.joined(separator: " · "))
                        .font(Theme.fonte(.footnote))
                        .foregroundStyle(Theme.textoSecundario)
                }
                Spacer(minLength: 8)
                Text(lancamento.valorCentavos < 0 ? "−\(Fmt.reais(-lancamento.valorCentavos))" : Fmt.reais(lancamento.valorCentavos))
                    .font(Theme.fonte(.headline, peso: .bold))
                    .foregroundStyle(lancamento.valorCentavos < 0 ? Theme.sucesso : Theme.texto)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ordenadas) { pessoa in
                        let sugerida = sugestao?.familiar.id == pessoa.id
                        Button { withAnimation(.snappy) { store.atribuir(lancamento, a: pessoa, origem: sugerida ? .sugestao : .manual) } } label: {
                            HStack(spacing: 6) {
                                Avatar(familiar: pessoa, tamanho: 26)
                                Text(pessoa.ehTitular ? "Eu" : pessoa.nome)
                                    .font(Theme.fonte(.subheadline, peso: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Theme.texto)
                            .padding(.leading, 6)
                            .padding(.trailing, 12)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(sugerida ? Theme.roxo.opacity(0.25) : Color.clear))
                            .overlay(Capsule().stroke(sugerida ? Theme.roxo.opacity(0.7) : Color.clear, lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .vidroBotao(22)
                        .accessibilityLabel("\(lancamento.descricao) é de \(pessoa.ehTitular ? "mim" : pessoa.nome)")
                    }
                    NavigationLink(value: lancamento) {
                        Label("Dividir", systemImage: "plus")
                            .font(Theme.fonte(.subheadline, peso: .semibold))
                            .foregroundStyle(Theme.texto)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .vidroBotao(22)
                    .accessibilityLabel("Dividir \(lancamento.descricao) entre várias pessoas")
                }
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()

            if let sugestao {
                Label("Sugestão: \(sugestao.familiar.ehTitular ? "você" : sugestao.familiar.nome), nas últimas \(sugestao.vezes) vezes",
                      systemImage: "sparkles")
                    .font(Theme.fonte(.caption, peso: .medium))
                    .foregroundStyle(Theme.roxoClaro)
            }
        }
        .foregroundStyle(Theme.texto)
        .padding(16)
        .vidro(24)
    }

    /// A pessoa sugerida vem primeiro.
    private var ordenadas: [Familiar] {
        guard let s = sugestao else { return store.familiares }
        return [s.familiar] + store.familiares.filter { $0.id != s.familiar.id }
    }
}

/// Um gasto que já tem dono: toque para trocar ou dividir.
struct LinhaSeparada: View {
    @EnvironmentObject private var store: FamilyStore
    var lancamento: Lancamento

    var body: some View {
        let d = store.divisao(de: lancamento.id)
        let pessoas = (d?.partes ?? []).compactMap { store.familiar($0.familiarID) }
        NavigationLink(value: lancamento) {
            HStack(spacing: 12) {
                HStack(spacing: -8) {
                    ForEach(pessoas.prefix(3)) { Avatar(familiar: $0, tamanho: 28).overlay(Circle().stroke(Theme.fundo, lineWidth: 2)) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(lancamento.descricao)
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .lineLimit(1)
                    Text([store.donos(de: lancamento.id)?.capitalizedPrimeira, Fmt.data(lancamento.data), lancamento.textoParcela]
                            .compactMap { $0 }.joined(separator: " · "))
                        .font(Theme.fonte(.caption))
                        .foregroundStyle(Theme.textoSecundario)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(Fmt.reais(lancamento.valorCentavos))
                    .font(Theme.fonte(.subheadline, peso: .bold))
            }
            .foregroundStyle(Theme.texto)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Tirar o dono", systemImage: "arrow.uturn.backward") { withAnimation { store.removerDivisao(lancamento) } }
        }
        .accessibilityHint("Abre para trocar quem paga")
    }
}

extension String {
    /// "você e joão" → "Você e joão".
    var capitalizedPrimeira: String { prefix(1).uppercased() + dropFirst() }
}
