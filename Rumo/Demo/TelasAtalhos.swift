import SwiftUI

// MARK: - Importar

/// Importar: arquivo OFX/CSV, prints de fatura ou de dívida e prévia. Nada é lido nem gravado.
struct TelaImportar: View {
    let fechar: () -> Void
    @State private var aviso: String?

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Importar", fechar: fechar)
            if Amostras.ativas { HStack { SeloExemplo(); Spacer() } }

            Group {
                opcao(icone: "doc.text", titulo: "Arquivo da fatura", detalhe: "OFX ou CSV exportado pelo banco")
                opcao(icone: "photo.on.rectangle", titulo: "Prints da fatura", detalhe: "Para bancos que não exportam arquivo")
                opcao(icone: "doc.text.viewfinder", titulo: "Print de uma dívida", detalhe: "O app preenche os campos para você conferir")
            }
            .desligado(!Amostras.ativas)

            if Amostras.ativas {
                previa
            } else {
                Text("A importação ainda não está ligada. Nenhum arquivo ou foto é aberto.")
                    .font(.footnote).foregroundStyle(RumoCor.secundario)
            }
        }
        .overlay(alignment: .top) { AvisoDemo(texto: $aviso) }
    }

    @ViewBuilder
    private var previa: some View {

            TituloSecaoRumo(titulo: "Prévia", detalhe: "3 compras")
            VStack(spacing: 0) {
                ForEach(Array(Amostras.previaImportacao.enumerated()), id: \.offset) { i, item in
                    HStack {
                        Text(item.0).foregroundStyle(RumoCor.texto)
                        Spacer()
                        Text(DinheiroDemo.texto(item.1)).font(.body.monospacedDigit()).foregroundStyle(RumoCor.texto)
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                    if i < Amostras.previaImportacao.count - 1 {
                        Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                    }
                }
                Divider().overlay(RumoCor.bordaOpaca)
                HStack {
                    Text("Total lido").fontWeight(.semibold).foregroundStyle(RumoCor.texto)
                    Spacer()
                    Text(DinheiroDemo.texto(Amostras.previaImportacao.reduce(0) { $0 + $1.1 }))
                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(RumoCor.texto)
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 16)
            .vidroClaro(26)

            Text("Confira o total com o app do banco antes de importar.")
                .font(.footnote).foregroundStyle(RumoCor.secundario)

            BotaoPilula(titulo: "Importar 3 compras", icone: "square.and.arrow.down", estilo: .verde) {
                aviso = "Demonstração: nada foi importado. A importação chega na Etapa 7."
            }
    }

    private func opcao(icone: String, titulo: String, detalhe: String) -> some View {
        Button { aviso = "Demonstração: nenhum arquivo ou foto é aberto nesta etapa." } label: {
            HStack(spacing: 12) {
                IconeLista(icone: icone)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.body.weight(.medium)).foregroundStyle(RumoCor.texto)
                    Text(detalhe).font(.footnote).foregroundStyle(RumoCor.secundario)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
            }
            .padding(14)
            .vidroClaro(22)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Relatório

/// Relatório: sete seções, aviso de privacidade e Compartilhar inerte.
struct TelaRelatorio: View {
    let fechar: () -> Void
    @State private var aviso: String?

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Relatório", fechar: fechar)
            if Amostras.ativas {
                HStack { SeloExemplo(); Text("Dezembro de 2026 · corte 13/12").font(.subheadline).foregroundStyle(RumoCor.secundario); Spacer() }
            } else {
                Text("Sem dados para relatar ainda. Estas são as seções que o relatório vai ter.")
                    .font(.subheadline).foregroundStyle(RumoCor.secundario)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Amostras.secoesRelatorio.enumerated()), id: \.offset) { i, secao in
                    HStack(spacing: 12) {
                        Text("\(i + 1)")
                            .font(.footnote.weight(.bold).monospacedDigit())
                            .foregroundStyle(RumoCor.destaque)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(RumoCor.destaqueClaro))
                            .accessibilityHidden(true)
                        Text(secao).foregroundStyle(RumoCor.texto)
                        Spacer()
                        if Amostras.ativas {
                            Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(RumoCor.destaque)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                    if i < Amostras.secoesRelatorio.count - 1 {
                        Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 16)
            .vidroClaro(26)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield").foregroundStyle(RumoCor.destaque).accessibilityHidden(true)
                    Text("Privacidade").font(.headline).foregroundStyle(RumoCor.texto)
                }
                Text("Nomes de pessoas, lojas e credores viram códigos (P01, C01, D01). Notas, prints e números de conta não entram. Depois de compartilhado, o arquivo sai do controle do app.")
                    .font(.subheadline).foregroundStyle(RumoCor.texto)
            }
            .cartaoRumo(24)

            if Amostras.ativas {
            VStack(alignment: .leading, spacing: 6) {
                Text("Prévia").font(.footnote).foregroundStyle(RumoCor.secundario)
                Text("# RUMO-MD/1 • 2026-12\n## Resumo do mês\nEntradas R$ 1.800,00 | Saídas R$ 130,00 …")
                    .font(.footnote.monospaced())
                    .foregroundStyle(RumoCor.texto)
            }
            .cartaoRumo(24)
            }

            BotaoPilula(titulo: "Compartilhar", icone: "square.and.arrow.up", estilo: .escuro) {
                aviso = "Demonstração: nada foi compartilhado. O relatório chega na Etapa 19."
            }
            .desligado(!Amostras.ativas)
        }
        .overlay(alignment: .top) { AvisoDemo(texto: $aviso) }
    }
}

// MARK: - Ajustes

/// Ajustes: segurança, categorias, orçamento, chave e histórico, todos fictícios.
/// Inclui a galeria de estados (vazio, carregando, erro, sucesso), só nesta etapa.
struct TelaAjustes: View {
    let fechar: () -> Void
    @State private var faceID = true
    @State private var ocultar = false
    @State private var mostrarGaleria = false

    private var versao: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        let c = info?["RumoCommit"] as? String ?? "local"
        return "Versão \(v) · build \(b) · \(String(c.prefix(7)))"
    }

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Ajustes", fechar: fechar)
            if Amostras.ativas {
                HStack { SeloExemplo(); Spacer() }
            } else {
                Text("Estes ajustes passam a valer conforme cada recurso for ligado.")
                    .font(.subheadline).foregroundStyle(RumoCor.secundario)
            }

            Group {
            grupo("Segurança") {
                Toggle("Face ID ao abrir", isOn: $faceID)
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                Toggle("Ocultar saldo", isOn: $ocultar)
            }
            grupo("Organização") {
                linha("Categorias", Amostras.ativas ? "12" : "—", icone: "tag")
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Orçamento do mês", Amostras.ativas ? "R$ 1.000,00" : "—", icone: "chart.bar")
            }
            grupo("Assistente") {
                linha("Chave do Gemini", "não cadastrada", icone: "key")
                Divider().overlay(RumoCor.bordaOpaca.opacity(0.6))
                linha("Histórico de envios", "0", icone: "clock.arrow.circlepath")
            }
            }
            .desligado(!Amostras.ativas)

            #if DEBUG
            // A galeria de estados existe só em builds de depuração.
            grupo("Protótipo") {
                Button { mostrarGaleria = true } label: {
                    linha("Galeria de estados", "vazio, carregando, erro", icone: "square.grid.2x2")
                }
                .buttonStyle(.plain)
            }
            #endif

            Text(versao)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(RumoCor.secundario)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .tint(RumoCor.destaque)
        .sheet(isPresented: $mostrarGaleria) {
            ZStack {
                FundoRumo()
                #if DEBUG
                GaleriaEstados(fechar: { mostrarGaleria = false })
                #endif
            }
        }
    }

    private func grupo<C: View>(_ titulo: String, @ViewBuilder _ conteudo: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo).font(.subheadline.weight(.medium)).foregroundStyle(RumoCor.secundario)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { conteudo() }
                .foregroundStyle(RumoCor.texto)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .vidroClaro(24)
        }
    }

    private func linha(_ rotulo: String, _ valor: String, icone: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icone).foregroundStyle(RumoCor.destaque).frame(width: 24).accessibilityHidden(true)
            Text(rotulo).foregroundStyle(RumoCor.texto)
            Spacer()
            Text(valor).foregroundStyle(RumoCor.secundario)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(RumoCor.apagado).accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Galeria de estados (só em builds de depuração)

#if DEBUG

/// Vazio, carregando, erro e sucesso, para validar o visual de cada um.
struct GaleriaEstados: View {
    let fechar: () -> Void

    var body: some View {
        TelaRolavel {
            CabecalhoFolha(titulo: "Estados", fechar: fechar)
            estado(icone: "tray", cor: RumoCor.secundario, fundo: .white.opacity(0.8),
                   titulo: "Nada por aqui ainda", texto: "Importe a fatura ou lance o primeiro gasto.", botao: "Lançar gasto")
            VStack(spacing: 12) {
                ProgressView().controlSize(.large).tint(RumoCor.destaque)
                Text("Lendo a fatura…").font(.subheadline).foregroundStyle(RumoCor.texto)
            }
            .frame(maxWidth: .infinity)
            .cartaoRumo()
            .accessibilityElement(children: .combine)
            estado(icone: "exclamationmark.triangle.fill", cor: RumoCor.erro, fundo: RumoCor.erroFundo,
                   titulo: "Não consegui ler o arquivo", texto: "Use o OFX ou o CSV exportado pelo banco.", botao: "Tentar de novo")
            estado(icone: "checkmark.circle.fill", cor: RumoCor.destaque, fundo: RumoCor.destaqueClaro,
                   titulo: "Fatura importada", texto: "3 compras, total de R$ 239,30.", botao: nil)
        }
    }

    private func estado(icone: String, cor: Color, fundo: Color, titulo: String, texto: String, botao: String?) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icone)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(cor)
                .frame(width: 60, height: 60)
                .background(Circle().fill(fundo))
                .accessibilityHidden(true)
            Text(titulo).font(.headline).foregroundStyle(RumoCor.texto).multilineTextAlignment(.center)
            Text(texto).font(.subheadline).foregroundStyle(RumoCor.secundario).multilineTextAlignment(.center)
            if let botao {
                BotaoPilula(titulo: botao, estilo: .escuro) {}
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .cartaoRumo()
    }
}
#endif
