import SwiftUI

/// Dividir um gasto: quem paga, como dividir e quanto cada um.
/// Em reais ou em %, dá para digitar o valor exato de alguém: o que falta
/// é repartido sozinho entre quem ainda não foi digitado.
struct SplitView: View {
    @EnvironmentObject private var store: FamilyStore
    @Environment(\.dismiss) private var fechar
    let lancamento: Lancamento

    @State private var selecionados: [UUID] = []
    @State private var modo: ModoDivisao = .iguais
    @State private var valores: [UUID: Int] = [:]
    @State private var percentuais: [UUID: Int] = [:]
    @State private var concluido = false
    @State private var iniciado = false
    /// O que está escrito em cada campo (reais ou %).
    @State private var textos: [UUID: String] = [:]
    /// Quem teve o valor digitado, do mais antigo ao mais recente.
    @State private var fixos: [UUID] = []
    @FocusState private var campo: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                BotaoVoltar(titulo: "Voltar aos gastos")
                resumoDoGasto

                passo("Quem vai pagar?")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(store.familiares) { pessoa in botaoPessoa(pessoa) }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)

                passo("Como dividir?")
                Segmentos(opcoes: [(id: ModoDivisao.iguais, titulo: "Iguais"),
                                   (id: ModoDivisao.valores, titulo: "Em reais"),
                                   (id: ModoDivisao.porcentagem, titulo: "Em %")],
                          selecao: Binding(get: { modo == .unico ? .iguais : modo }, set: trocarModo))

                passo("Quanto cada um paga")
                VStack(spacing: 0) {
                    ForEach(selecionadosOrdenados) { pessoa in linhaValor(pessoa) }
                    Label(textoConferencia, systemImage: fecha ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .font(Theme.fonte(.subheadline, peso: .semibold))
                        .foregroundStyle(fecha ? Theme.sucesso : Theme.alertaTexto)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                .padding(.horizontal, 16)
                .vidro(22)

                if concluido {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Pronto! O gasto foi dividido.", systemImage: "checkmark.circle.fill")
                            .font(Theme.fonte(.headline))
                            .foregroundStyle(Theme.sucesso)
                        HStack(spacing: 10) {
                            BotaoDesfazer(titulo: "Desfazer") {
                                store.desfazerUltima()
                                concluido = false
                            }
                            BotaoVidro(titulo: "Voltar aos gastos") { fechar() }
                        }
                    }
                    .padding(16)
                    .vidro(22)
                } else {
                    BotaoPrincipal(titulo: fecha ? "Confirmar divisão" : "Ajuste os valores", habilitado: fecha) {
                        confirmar()
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: preparar)
    }

    // MARK: Partes da tela

    private var resumoDoGasto: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Dividir gasto")
                .font(Theme.fonte(.subheadline, peso: .semibold))
                .foregroundStyle(Theme.textoSecundario)
            Text(lancamento.descricao)
                .font(Theme.fonte(.title2, peso: .bold))
                .foregroundStyle(Theme.texto)
            HStack {
                Text(textoData).font(Theme.fonte(.subheadline)).foregroundStyle(Theme.textoSecundario)
                Spacer()
                Text(Fmt.reais(lancamento.valorCentavos))
                    .font(Theme.fonte(.title2, peso: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.texto)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var textoData: String {
        let cartao = store.cartao(lancamento.cartaoID).map { store.config($0).apelido }
        return [Fmt.data(lancamento.data), cartao].compactMap { $0 }.joined(separator: " · ")
    }

    private func passo(_ titulo: String) -> some View {
        Text(titulo)
            .font(Theme.fonte(.footnote, peso: .semibold))
            .foregroundStyle(Theme.textoSecundario)
            .textCase(.uppercase)
            .padding(.bottom, -8)
            .accessibilityAddTraits(.isHeader)
    }

    /// Pílula com avatar; marcada fica clara.
    private func botaoPessoa(_ pessoa: Familiar) -> some View {
        let marcado = selecionados.contains(pessoa.id)
        return Button { alternar(pessoa) } label: {
            HStack(spacing: 8) {
                Avatar(familiar: pessoa, tamanho: 26)
                Text(pessoa.rotulo)
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .lineLimit(1)
                if marcado {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                }
            }
            .foregroundStyle(marcado ? Theme.principalTexto : Theme.texto)
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(marcado ? Theme.principalFundo : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .vidroBotao(20)
        .frame(minHeight: 44)
        .accessibilityLabel(pessoa.ehTitular ? "Eu" : pessoa.nome)
        .accessibilityAddTraits(marcado ? .isSelected : [])
    }

    private func linhaValor(_ pessoa: Familiar) -> some View {
        HStack(spacing: 10) {
            Avatar(familiar: pessoa, tamanho: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(pessoa.rotulo).font(Theme.fonte(.body, peso: .semibold)).lineLimit(1)
                if modo == .porcentagem {
                    Text("\(percentuais[pessoa.id] ?? 0)%").font(Theme.fonte(.caption)).foregroundStyle(Theme.textoSecundario)
                }
            }
            Spacer(minLength: 6)
            if modo == .valores || modo == .porcentagem {
                campoValor(pessoa)
            } else {
                Text(Fmt.reais(valorAtual(pessoa.id)))
                    .font(Theme.fonte(.body, peso: .semibold))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(Theme.texto)
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
    }

    /// Campo para digitar o valor exato: "R$ [100,00]" ou "[70] %".
    private func campoValor(_ pessoa: Familiar) -> some View {
        let emReais = modo == .valores
        let digitado = fixos.contains(pessoa.id)
        return HStack(spacing: 4) {
            if emReais { Text("R$").foregroundStyle(Theme.textoSecundario) }
            TextField("0", text: Binding(
                get: { textos[pessoa.id] ?? "" },
                set: { digitar(pessoa.id, $0) }))
                .keyboardType(emReais ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($campo, equals: pessoa.id)
                .frame(width: emReais ? 84 : 44)
            if !emReais { Text("%").foregroundStyle(Theme.textoSecundario) }
        }
        .font(Theme.fonte(.body, peso: .semibold))
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(digitado ? 0.16 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(campo == pessoa.id ? Theme.roxo : Color.clear, lineWidth: 1.5))
        .frame(minHeight: 44)
        .accessibilityLabel(emReais ? "Valor de \(pessoa.rotulo)" : "Porcentagem de \(pessoa.rotulo)")
    }

    // MARK: Regras

    private var selecionadosOrdenados: [Familiar] {
        store.familiares.filter { selecionados.contains($0.id) }
    }

    private func preparar() {
        guard !iniciado else { return }
        iniciado = true
        if let d = store.divisao(de: lancamento.id), d.partes.count > 1 {
            selecionados = d.partes.map(\.familiarID)
            modo = d.modo == .unico ? .iguais : d.modo
            for p in d.partes {
                valores[p.familiarID] = p.valorCentavos
                percentuais[p.familiarID] = p.percentual ?? 0
            }
            atualizarTextos(exceto: nil)
        } else {
            reiniciarValores()
        }
    }

    private func alternar(_ pessoa: Familiar) {
        if let i = selecionados.firstIndex(of: pessoa.id) {
            selecionados.remove(at: i)
        } else {
            selecionados.append(pessoa.id)
        }
        // Mantém a ordem da família (a mesma dos botões).
        selecionados = store.familiares.map(\.id).filter { selecionados.contains($0) }
        concluido = false
        reiniciarValores()
    }

    private func trocarModo(_ m: ModoDivisao) {
        modo = m
        concluido = false
        reiniciarValores()
    }

    /// Ao mudar pessoas ou modo, começa sempre de partes iguais.
    private func reiniciarValores() {
        let iguais = SplitCalculator.iguais(total: lancamento.valorCentavos, pessoas: selecionados)
        valores = Dictionary(uniqueKeysWithValues: iguais.map { ($0.familiarID, $0.valorCentavos) })
        percentuais = Dictionary(uniqueKeysWithValues: iguais.map { ($0.familiarID, $0.percentual ?? 0) })
        fixos = []
        atualizarTextos(exceto: nil)
    }

    /// A pessoa digitou um valor: ele fica fixo e o resto do total é repartido
    /// entre os outros. Se todos já foram digitados, o mais antigo volta a ser automático.
    private func digitar(_ id: UUID, _ texto: String) {
        concluido = false
        let permitido = String(texto.filter { $0.isNumber || $0 == "," || $0 == "." }.prefix(12))
        textos[id] = permitido
        fixos.removeAll { $0 == id }
        fixos.append(id)
        while fixos.count >= selecionados.count, fixos.count > 1 { fixos.removeFirst() }
        if modo == .valores {
            valores[id] = permitido.isEmpty ? 0 : (LeitorFatura.centavos(permitido) ?? 0)
        } else {
            percentuais[id] = min(100, Int(permitido.filter(\.isNumber)) ?? 0)
        }
        redistribuir(exceto: id)
    }

    /// Reparte o que falta entre quem não foi digitado.
    private func redistribuir(exceto editando: UUID) {
        let livres = selecionados.filter { !fixos.contains($0) }
        guard !livres.isEmpty else { return }
        if modo == .valores {
            let usado = fixos.reduce(0) { $0 + (valores[$1] ?? 0) }
            let resto = max(0, lancamento.valorCentavos - usado)
            for p in SplitCalculator.iguais(total: resto, pessoas: livres) { valores[p.familiarID] = p.valorCentavos }
        } else {
            let usado = fixos.reduce(0) { $0 + (percentuais[$1] ?? 0) }
            let resto = max(0, 100 - usado)
            for (i, id) in livres.enumerated() {
                percentuais[id] = resto / livres.count + (i < resto % livres.count ? 1 : 0)
            }
        }
        atualizarTextos(exceto: editando)
    }

    /// Escreve nos campos os valores calculados (menos no que está sendo digitado).
    private func atualizarTextos(exceto editando: UUID?) {
        for id in selecionados where id != editando {
            if modo == .valores {
                let c = valores[id] ?? 0
                textos[id] = "\(c / 100),\(String(format: "%02d", c % 100))"
            } else {
                textos[id] = "\(percentuais[id] ?? 0)"
            }
        }
    }

    private func valorAtual(_ id: UUID) -> Int {
        switch modo {
        case .porcentagem:
            return Int((Double(lancamento.valorCentavos) * Double(percentuais[id] ?? 0) / 100).rounded())
        default:
            return valores[id] ?? 0
        }
    }

    private var conferencia: SplitCalculator.Conferencia {
        guard selecionados.count >= 2 else { return .falta(0) }
        switch modo {
        case .porcentagem: return SplitCalculator.conferirPercentuais(selecionados.map { percentuais[$0] ?? 0 })
        default: return SplitCalculator.conferirValores(total: lancamento.valorCentavos, valores: selecionados.map { valores[$0] ?? 0 })
        }
    }

    private var fecha: Bool { selecionados.count >= 2 && conferencia == .fecha }

    private var textoConferencia: String {
        if selecionados.count < 2 { return "Escolha pelo menos 2 pessoas no passo 1." }
        let emReais = modo != .porcentagem
        switch conferencia {
        case .fecha: return emReais ? "A conta fecha: \(Fmt.reais(lancamento.valorCentavos))" : "A conta fecha: 100%"
        case .falta(let n): return "Ainda falta dividir \(emReais ? Fmt.reais(n) : "\(n)%")"
        case .passou(let n): return "Passou \(emReais ? Fmt.reais(n) : "\(n)%") do total"
        }
    }

    private func confirmar() {
        let partes: [Parte]?
        switch modo {
        case .iguais, .unico:
            partes = SplitCalculator.iguais(total: lancamento.valorCentavos, pessoas: selecionados)
        case .valores:
            partes = SplitCalculator.porValores(total: lancamento.valorCentavos, valores: selecionados.map { ($0, valores[$0] ?? 0) })
        case .porcentagem:
            partes = SplitCalculator.porPercentual(total: lancamento.valorCentavos, percentuais: selecionados.map { ($0, percentuais[$0] ?? 0) })
        }
        guard let partes, store.dividir(lancamento, modo: modo, partes: partes) else { return }
        withAnimation { concluido = true }
    }
}
