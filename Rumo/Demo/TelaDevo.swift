import SwiftUI

/// Devo: total, quanto sai por mês, quitação, três tipos de credor, detalhe e estratégias.
struct TelaDevo: View {
    @State private var detalhe: Amostras.Divida?
    @State private var estrategia = 0

    var body: some View {
        TelaRolavel {
            CabecalhoRumo(titulo: "Devo", subtitulo: "Tudo o que falta pagar")
                .padding(.top, RumoEspaco.p)

            if Amostras.ativas {
                conteudo
            } else {
                EstadoVazioRumo(icone: "creditcard",
                                titulo: "Nenhuma dívida cadastrada",
                                texto: "Aqui vão ficar o que você deve a pessoas, a apps e financeiras e o consignado da carteira de trabalho.")
            }
        }
        .sheet(item: $detalhe) { d in
            ZStack {
                FundoRumo()
                DetalheDivida(divida: d, fechar: { detalhe = nil })
            }
        }
    }

    @ViewBuilder
    private var conteudo: some View {
            resumo

            TituloSecaoRumo(titulo: "Por tipo de credor")
            ForEach(Amostras.TipoCredor.allCases, id: \.self) { tipo in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: tipo.icone).foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                        Text(tipo.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(RumoCor.texto)
                        Text("· \(tipo.explicacao)").font(.footnote).foregroundStyle(RumoCor.secundario)
                            .lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(Amostras.dividas.filter { $0.tipo == tipo }) { d in
                        Button { detalhe = d } label: { LinhaDivida(divida: d) }
                            .buttonStyle(.plain)
                    }
                }
            }

            estrategias
    }

    private var resumo: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Total devido").font(.subheadline).foregroundStyle(RumoCor.secundario)
                Spacer()
                SeloExemplo()
            }
            ValorGrande(centavos: Amostras.totalDevido, tamanho: 46)
            HStack(spacing: 12) {
                indicador("Sai por mês", DinheiroDemo.texto(Amostras.parcelasMes), "R$ 200 já vêm descontados do salário")
                indicador("Quitação", "jun/2027", "se nada mudar")
            }
        }
        .cartaoRumo()
    }

    private func indicador(_ titulo: String, _ valor: String, _ nota: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.footnote).foregroundStyle(RumoCor.secundario)
            Text(valor).font(.headline.monospacedDigit()).foregroundStyle(RumoCor.texto)
            Text(nota).font(.caption).foregroundStyle(RumoCor.secundario)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var estrategias: some View {
        VStack(alignment: .leading, spacing: 12) {
            TituloSecaoRumo(titulo: "Estratégias de quitação")
            HStack(spacing: 8) {
                PilulaFiltro(titulo: "Avalanche", selecionado: estrategia == 0) { estrategia = 0 }
                PilulaFiltro(titulo: "Bola de neve", selecionado: estrategia == 1) { estrategia = 1 }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(estrategia == 0
                     ? "Paga primeiro a dívida com maior juro. Costuma sair mais barato."
                     : "Paga primeiro a menor dívida. Dá vitórias rápidas e libera parcelas antes.")
                    .font(.subheadline).foregroundStyle(RumoCor.texto)
                HStack {
                    Text("Ordem").font(.footnote).foregroundStyle(RumoCor.secundario)
                    Spacer()
                    Text(estrategia == 0 ? "App → Consignado → Pessoa" : "Pessoa → App → Consignado")
                        .font(.footnote.weight(.semibold)).foregroundStyle(RumoCor.texto)
                }
                HStack {
                    Text("Juros estimados").font(.footnote).foregroundStyle(RumoCor.secundario)
                    Spacer()
                    Text(estrategia == 0 ? "R$ 182,40" : "R$ 236,10")
                        .font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                }
                HStack {
                    Text("Fim das dívidas").font(.footnote).foregroundStyle(RumoCor.secundario)
                    Spacer()
                    Text(estrategia == 0 ? "mai/2027" : "jun/2027")
                        .font(.footnote.weight(.semibold)).foregroundStyle(RumoCor.texto)
                }
                Text("Simulação de exemplo. O cálculo real chega na Etapa 13.")
                    .font(.caption).foregroundStyle(RumoCor.secundario)
            }
            .cartaoRumo(24)
        }
    }
}

struct LinhaDivida: View {
    let divida: Amostras.Divida

    var body: some View {
        HStack(spacing: 12) {
            IconeLista(icone: divida.tipo.icone)
            VStack(alignment: .leading, spacing: 2) {
                Text(divida.credor).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                Text("\(DinheiroDemo.texto(divida.parcela))/mês · \(divida.restantes)")
                    .font(.footnote).foregroundStyle(RumoCor.secundario)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(DinheiroDemo.texto(divida.saldo))
                    .font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                Text(divida.juros).font(.caption).foregroundStyle(RumoCor.secundario)
            }
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
        }
        .padding(14)
        .vidroClaro(22)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre o detalhe")
    }
}

/// Detalhe de uma dívida, com o trilho "Deslize para registrar" (só demonstração).
struct DetalheDivida: View {
    let divida: Amostras.Divida
    let fechar: () -> Void

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: divida.credor, fechar: fechar)
            HStack { SeloExemplo(); Text(divida.tipo.rawValue).font(.subheadline).foregroundStyle(RumoCor.secundario); Spacer() }

            VStack(alignment: .leading, spacing: 8) {
                Text("Saldo devedor").font(.subheadline).foregroundStyle(RumoCor.secundario)
                ValorGrande(centavos: divida.saldo, tamanho: 44)
            }
            .cartaoRumo()

            VStack(spacing: 0) {
                linha("Parcela", DinheiroDemo.texto(divida.parcela))
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Parcelas", divida.restantes)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Juros", divida.juros)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Quitação prevista", divida.quitacao)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Cobrança", divida.tipo == .consignado ? "Desconto em folha" : "Pagamento manual")
            }
            .padding(.horizontal, 16)
            .vidroClaro(24)

            TituloSecaoRumo(titulo: "Histórico")
            VStack(alignment: .leading, spacing: 8) {
                Text("15/11/2026 · \(DinheiroDemo.texto(divida.parcela)) pagos").foregroundStyle(RumoCor.texto)
                Text("15/10/2026 · \(DinheiroDemo.texto(divida.parcela)) pagos").foregroundStyle(RumoCor.texto)
            }
            .font(.subheadline.monospacedDigit())
            .cartaoRumo(24)

            TrilhoDeslizar(titulo: "Deslize para registrar")
                .padding(.top, 8)
        }
    }

    private func linha(_ rotulo: String, _ valor: String) -> some View {
        HStack {
            Text(rotulo).foregroundStyle(RumoCor.secundario)
            Spacer()
            Text(valor).fontWeight(.medium).foregroundStyle(RumoCor.texto)
        }
        .font(.subheadline)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}
