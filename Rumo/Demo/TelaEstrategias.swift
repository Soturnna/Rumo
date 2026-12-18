import SwiftUI

/// Etapa 13 · Devo › Estratégias de quitação: avalanche × bola de neve com o mesmo orçamento mensal.
/// Só simula: nenhum pagamento é gravado.
struct SecaoEstrategias: View {
    @EnvironmentObject private var store: RumoStore
    @State private var abrir = false

    var body: some View {
        let entrada = store.estado.entradaSimulacao()
        VStack(alignment: .leading, spacing: 8) {
            TituloSecaoRumo(titulo: "Estratégias de quitação")
            if entrada.elegiveis.isEmpty {
                Text(entrada.foraDaConta.isEmpty
                     ? "Cadastre dívidas com saldo, parcela e taxa para comparar estratégias."
                     : "Nenhuma dívida tem taxa e parcela informadas ainda. Complete em Editar para comparar.")
                    .font(.footnote).foregroundStyle(RumoCor.secundario)
            } else {
                Button { abrir = true } label: {
                    HStack(spacing: 12) {
                        IconeLista(icone: "arrow.triangle.branch")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Comparar avalanche e bola de neve").font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                            Text("\(entrada.elegiveis.count) dívida(s) na conta · mesmo valor por mês")
                                .font(.footnote).foregroundStyle(RumoCor.secundario)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado)
                    }
                    .padding(14)
                    .vidroClaro(22)
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $abrir) { ComparadorEstrategias(entrada: entrada) }
    }
}

struct ComparadorEstrategias: View {
    let entrada: EntradaSimulacao
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var orcamentoTexto: String
    @State private var tabela: EstrategiaQuitacao?

    init(entrada: EntradaSimulacao) {
        self.entrada = entrada
        _orcamentoTexto = State(initialValue: Dinheiro.campo(entrada.folha + entrada.caixa))
    }

    var body: some View {
        let orcamento = Dinheiro.ler(orcamentoTexto) ?? 0
        let inicio = DiaCivil.hoje().competencia.deslocar(1)
        let av = SimuladorDividas.simular(entrada.elegiveis, orcamento: orcamento, estrategia: .avalanche, inicio: inicio)
        let bn = SimuladorDividas.simular(entrada.elegiveis, orcamento: orcamento, estrategia: .bolaDeNeve, inicio: inicio)
        let oculto = store.estado.ocultarSaldo
        NavigationStack {
            Form {
                Section {
                    CampoValor(rotulo: "Orçamento mensal para dívidas", texto: $orcamentoTexto)
                } header: {
                    Text("Quanto vai para as dívidas por mês")
                } footer: {
                    Text(entrada.folha > 0
                         ? "Inclui \(Dinheiro.texto(entrada.folha)) descontados em folha (consignado). Sugestão inicial: a soma das parcelas."
                         : "Sugestão inicial: a soma das parcelas. Aumente para ver o efeito de pagar mais.")
                }

                if case .deficit(let d) = av.parada {
                    Section {
                        Label("Faltam \(Dinheiro.texto(d)) por mês só para os mínimos. Aumente o orçamento.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(RumoCor.erro)
                    }
                } else {
                    Section("Resultado") {
                        HStack(alignment: .top, spacing: 12) {
                            coluna(av, oculto: oculto)
                            Divider()
                            coluna(bn, oculto: oculto)
                        }
                        .padding(.vertical, 4)
                        if let ja = av.mesesAteQuitar, let jb = bn.mesesAteQuitar {
                            let dif = bn.jurosTotal - av.jurosTotal
                            Text(dif == 0 && ja == jb
                                 ? "As duas dão o mesmo resultado aqui."
                                 : "Avalanche paga \(oculto ? "R$ ••••" : Dinheiro.texto(abs(dif))) \(dif >= 0 ? "a menos" : "a mais") de juros"
                                   + (ja != jb ? " e termina \(abs(ja - jb)) mês(es) \(ja < jb ? "antes" : "depois")." : "."))
                                .font(.subheadline.weight(.medium))
                        }
                        Button("Ver mês a mês · Avalanche") { tabela = .avalanche }
                        Button("Ver mês a mês · Bola de neve") { tabela = .bolaDeNeve }
                    }
                    Section("Ordem da sobra") {
                        linhaOrdem("Avalanche", av)
                        linhaOrdem("Bola de neve", bn)
                    }
                }

                Section("Premissas") {
                    Text("Juros ao mês sobre o saldo, no começo de cada mês, arredondados ao centavo. Primeiro os mínimos; a sobra vai para a dívida da vez e, quando uma termina, a parcela dela passa para a próxima. O orçamento fica fixo.")
                    Text("Consignado: só a parcela da folha, a não ser que o contrato permita antecipar.")
                    Text("É uma simulação: nenhum pagamento é gravado.")
                }
                .font(.footnote)
                if !entrada.foraDaConta.isEmpty {
                    Section("Fora da conta") {
                        ForEach(entrada.foraDaConta, id: \.nome) { f in
                            Text("\(f.nome): \(f.motivo)").font(.footnote)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Estratégias")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
            .sheet(item: $tabela) { e in
                TabelaMesAMes(resultado: e == .avalanche ? av : bn, dividas: entrada.elegiveis, oculto: oculto)
            }
        }
        .tint(RumoCor.destaque)
    }

    private func coluna(_ r: ResultadoSimulacao, oculto: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(r.estrategia.nome).font(.headline)
            Text(r.estrategia.explicacao).font(.caption).foregroundStyle(RumoCor.secundario)
            switch r.parada {
            case .quitado:
                Text("\(r.meses.count) meses").font(.title3.weight(.semibold).monospacedDigit())
                if let t = r.termino { Text("termina em \(t.curto)").font(.footnote) }
                Text("juros \(oculto ? "R$ ••••" : Dinheiro.texto(r.jurosTotal))").font(.footnote.monospacedDigit())
                Text("total pago \(oculto ? "R$ ••••" : Dinheiro.texto(r.totalPago))").font(.footnote.monospacedDigit())
            case .naoDiminui:
                Text("O saldo não diminui com este orçamento.").font(.footnote).foregroundStyle(RumoCor.erro)
            case .limiteMeses:
                Text("Mais de 50 anos: sem data.").font(.footnote).foregroundStyle(RumoCor.erro)
            case .deficit:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func linhaOrdem(_ nome: String, _ r: ResultadoSimulacao) -> some View {
        let nomes = r.ordem.compactMap { id in entrada.elegiveis.first { $0.id == id }?.nome }
        return VStack(alignment: .leading, spacing: 2) {
            Text(nome).font(.subheadline.weight(.medium))
            Text(nomes.joined(separator: " → ")).font(.footnote).foregroundStyle(RumoCor.secundario)
        }
    }
}

struct TabelaMesAMes: View {
    let resultado: ResultadoSimulacao
    let dividas: [DividaSimulada]
    let oculto: Bool
    @Environment(\.dismiss) private var fechar

    var body: some View {
        NavigationStack {
            List {
                ForEach(resultado.meses, id: \.numero) { m in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Mês \(m.numero) · \(m.competencia.curto)").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("juros \(v(m.juros))").font(.caption.monospacedDigit()).foregroundStyle(RumoCor.secundario)
                        }
                        ForEach(dividas) { d in
                            HStack {
                                Text(d.nome).font(.footnote)
                                Spacer()
                                Text(v(m.saldos[d.id] ?? 0)).font(.footnote.monospacedDigit())
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle(resultado.estrategia.nome)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
        }
        .tint(RumoCor.destaque)
    }

    private func v(_ c: Int) -> String { oculto ? "R$ ••••" : Dinheiro.texto(c) }
}
