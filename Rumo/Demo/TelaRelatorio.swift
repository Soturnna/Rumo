import SwiftUI

/// Etapa 19 · Relatório RUMO-MD/1: escolher o mês, ver a prévia filtrada e só então compartilhar.
/// Nada é enviado automaticamente; o app não sabe se o destino recebeu nem qual agente foi escolhido.
struct TelaRelatorio: View {
    let fechar: () -> Void
    @EnvironmentObject private var store: RumoStore
    @State private var competencia = DiaCivil.hoje().competencia
    @State private var mapa = MapaCodigos()
    @State private var conteudo: ConteudoSeguro?
    @State private var erro: String?
    @State private var compartilhando: ([Any], RegistroEnvio.Canal)?
    @State private var entendeu = false

    var body: some View {
        let hoje = DiaCivil.hoje()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Mês", selection: $competencia) {
                        ForEach(0..<6, id: \.self) { k in
                            let c = hoje.competencia.deslocar(-k)
                            Text(c.nome).tag(c)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: competencia) { _, _ in gerar(hoje) }

                    VStack(alignment: .leading, spacing: 6) {
                        Label("O que sai do iPhone", systemImage: "lock.shield").font(.subheadline.weight(.semibold))
                        Text("Só números, datas, categorias padrão e códigos (C01, D01…) que valem só neste documento. Descrições, notas, nomes de lojas, pessoas, credores, cartões e contas não saem. A prévia abaixo é exatamente o arquivo.")
                            .font(.footnote).foregroundStyle(RumoCor.secundario)
                    }
                    .padding(14)
                    .vidroClaro(20)

                    if let erro {
                        Text(erro).font(.footnote).foregroundStyle(RumoCor.erro)
                    }
                    if let conteudo {
                        Text(conteudo.texto)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .vidroClaro(20)
                            .accessibilityIdentifier("previa-relatorio")

                        Toggle("Revisei a prévia e quero compartilhar", isOn: $entendeu)
                            .font(.subheadline)
                        BotaoPilula(titulo: "Compartilhar \(RelatorioMD.nomeArquivo(competencia))", icone: "square.and.arrow.up", estilo: .verde) {
                            compartilhar(conteudo, comoTexto: false)
                        }
                        .disabled(!entendeu).opacity(entendeu ? 1 : 0.5)
                        BotaoPilula(titulo: "Compartilhar como texto", icone: "text.alignleft", estilo: .vidro) {
                            compartilhar(conteudo, comoTexto: true)
                        }
                        .disabled(!entendeu).opacity(entendeu ? 1 : 0.5)
                        Text("Use “como texto” se o app de destino não aceitar arquivo. Depois, escolha o projeto ou agente certo dentro do app (Claude, ChatGPT, Gemini ou Muse).")
                            .font(.caption).foregroundStyle(RumoCor.secundario)
                    }
                }
                .padding(.horizontal, RumoEspaco.margem)
                .padding(.vertical, 12)
            }
            .background(FundoRumo())
            .navigationTitle("Relatório")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
            .sheet(isPresented: Binding(get: { compartilhando != nil }, set: { if !$0 { compartilhando = nil } })) {
                if let comp = compartilhando {
                    FolhaCompartilhar(itens: comp.0) { entregue in
                        store.registrarEnvio(comp.1, escopo: escopo, entregue ? .entregueAoCompartilhador : .cancelado)
                        CompartilhadorIOS.limpar()
                        compartilhando = nil
                    }
                    .presentationDetents([.medium, .large])
                }
            }
        }
        .tint(RumoCor.destaque)
        .onAppear { gerar(hoje) }
        .onDisappear { CompartilhadorIOS.limpar() }
    }

    private var escopo: String { String(format: "%04d-%02d", competencia.ano, competencia.mes) }

    private func gerar(_ hoje: DiaCivil) {
        entendeu = false
        mapa = MapaCodigos()
        do {
            conteudo = try RelatorioMD.gerar(store.estado, competencia: competencia, corte: hoje, mapa: mapa)
            erro = nil
            store.registrarEnvio(.relatorioArquivo, escopo: escopo, .revisado)
        } catch {
            conteudo = nil
            self.erro = (error as? LocalizedError)?.errorDescription ?? "Não foi possível gerar o relatório."
        }
    }

    /// Registra a tentativa no cofre ANTES de abrir a folha; se o registro falhar, nada sai.
    private func compartilhar(_ c: ConteudoSeguro, comoTexto: Bool) {
        let canal: RegistroEnvio.Canal = comoTexto ? .relatorioTexto : .relatorioArquivo
        guard store.registrarEnvio(canal, escopo: escopo, .tentativa) else {
            erro = ErroSaida.registroFalhou.errorDescription
            store.erro = nil
            return
        }
        if comoTexto {
            compartilhando = ([c.texto], canal)
        } else {
            do {
                let url = try CompartilhadorIOS.arquivo(c, nome: RelatorioMD.nomeArquivo(competencia))
                compartilhando = ([url], canal)
            } catch {
                store.registrarEnvio(canal, escopo: escopo, .erro)
                erro = "Não foi possível preparar o arquivo. Nada saiu do iPhone."
            }
        }
    }
}
