import SwiftUI

/// Meta da mudança: quatro componentes, ritmo e cenários do que antecipa a data.
struct TelaMeta: View {
    var body: some View {
        let fracao = Double(Amostras.guardado) / Double(Amostras.totalMeta)
        TelaRolavel {
            CabecalhoRumo(titulo: "Meta", subtitulo: "Minha mudança")
                .padding(.top, RumoEspaco.p)
            if Amostras.ativas {
                conteudo(fracao)
            } else {
                EstadoVazioRumo(icone: "flag.checkered",
                                titulo: "Meta da mudança ainda não definida",
                                texto: "Você vai informar quanto precisa para caução, frete, móveis e reserva, e o app mostra quando dá para se mudar.")
            }
        }
    }

    @ViewBuilder
    private func conteudo(_ fracao: Double) -> some View {

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Guardado para a mudança").font(.subheadline).foregroundStyle(RumoCor.secundario)
                    Spacer()
                    SeloExemplo()
                }
                ValorGrande(centavos: Amostras.guardado, tamanho: 46)
                BarraRumo(fracao: fracao, cor: RumoCor.destaque)
                HStack {
                    Text("8% de \(DinheiroDemo.texto(Amostras.totalMeta))").font(.footnote).foregroundStyle(RumoCor.secundario)
                    Spacer()
                    Text("faltam \(DinheiroDemo.texto(Amostras.totalMeta - Amostras.guardado))")
                        .font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                }
            }
            .cartaoRumo()

            ritmo

            TituloSecaoRumo(titulo: "Do que é feita a meta")
            VStack(spacing: 0) {
                ForEach(Array(Amostras.partesMeta.enumerated()), id: \.element.id) { i, parte in
                    HStack(spacing: 12) {
                        IconeLista(icone: parte.icone)
                        Text(parte.nome).font(.body).foregroundStyle(RumoCor.texto)
                        Spacer()
                        Text(DinheiroDemo.texto(parte.valor)).font(.body.weight(.medium).monospacedDigit()).foregroundStyle(RumoCor.texto)
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                    if i < Amostras.partesMeta.count - 1 {
                        Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 16)
            .vidroClaro(26)

            TituloSecaoRumo(titulo: "O que antecipa a mudança")
            ForEach(Amostras.cenarios) { c in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                        Text(c.detalhe).font(.footnote).foregroundStyle(RumoCor.secundario)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(c.chegada).font(.headline).foregroundStyle(RumoCor.texto)
                        if let ganho = c.ganho {
                            Text(ganho).font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(RumoCor.destaque)
                                .background(Capsule().fill(RumoCor.destaqueClaro))
                        }
                    }
                }
                .padding(16)
                .vidroClaro(22)
                .accessibilityElement(children: .combine)
            }
            Text("Cenários de exemplo. As contas reais chegam nas Etapas 14 e 16.")
                .font(.caption).foregroundStyle(RumoCor.secundario)
    }

    private var ritmo: some View {
        HStack(spacing: 12) {
            bloco("Ritmo atual", "R$ 400/mês", "média de 3 meses")
            bloco("Para ago/2027", "R$ 600/mês", "faltam R$ 200/mês")
        }
    }

    private func bloco(_ titulo: String, _ valor: String, _ nota: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.footnote).foregroundStyle(RumoCor.secundario)
            Text(valor).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(RumoCor.texto)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(nota).font(.caption).foregroundStyle(RumoCor.secundario)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vidroClaro(24)
        .accessibilityElement(children: .combine)
    }
}
