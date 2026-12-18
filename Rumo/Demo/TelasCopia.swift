import SwiftUI
import UniformTypeIdentifiers

/// Exportar: pede o Face ID, depois uma senha (duas vezes) e gera o arquivo .rumo para salvar em Arquivos.
struct ExportarCopia: View {
    @EnvironmentObject private var store: RumoStore
    @EnvironmentObject private var lock: AppLock
    @Environment(\.dismiss) private var fechar
    @State private var senha = ""
    @State private var confirmar = ""
    @State private var gerando = false
    @State private var arquivo: URL?
    @State private var erro: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Senha (mínimo \(CopiaSeguranca.senhaMinima) caracteres)", text: $senha)
                        .textContentType(.newPassword)
                    SecureField("Repita a senha", text: $confirmar)
                        .textContentType(.newPassword)
                } footer: {
                    Text("Sem essa senha ninguém abre a cópia, nem você. O app não guarda a senha.")
                }
                if let erro { Section { Text(erro).foregroundStyle(RumoCor.erro) } }
                if let arquivo {
                    Section {
                        ShareLink(item: arquivo) {
                            Label("Salvar ou enviar a cópia", systemImage: "square.and.arrow.up")
                        }
                    } footer: {
                        Text("Escolha \"Salvar em Arquivos\". Depois de salvo, o arquivo temporário é apagado ao fechar.")
                    }
                } else {
                    Section {
                        Button(gerando ? "Gerando…" : "Gerar cópia") { Task { await gerar() } }
                            .disabled(gerando || senha.count < CopiaSeguranca.senhaMinima || senha != confirmar)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Exportar cópia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
        }
        .tint(RumoCor.destaque)
        .onDisappear { if let arquivo { try? FileManager.default.removeItem(at: arquivo) } }
    }

    private func gerar() async {
        erro = nil
        guard await lock.authenticate(reason: "Exportar uma cópia dos seus dados") else {
            erro = lock.errorMessage ?? "Exportação cancelada."
            return
        }
        gerando = true
        defer { gerando = false }
        let estado = store.estado, s = senha
        do {
            let dados = try await Task.detached(priority: .userInitiated) { try CopiaSeguranca.exportar(estado, senha: s) }.value
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(CopiaSeguranca.nomeArquivo())
            try dados.write(to: url, options: [.atomic, .completeFileProtection])
            arquivo = url
            senha = ""; confirmar = ""
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui criar a cópia."
        }
    }
}

/// Restaurar: escolhe o arquivo, digita a senha, vê o que vem e só então confirma.
struct RestaurarCopia: View {
    @EnvironmentObject private var store: RumoStore
    @Environment(\.dismiss) private var fechar
    @State private var escolher = false
    @State private var dados: Data?
    @State private var nome = ""
    @State private var senha = ""
    @State private var lido: EstadoPessoal?
    @State private var abrindo = false
    @State private var erro: String?
    @State private var confirmar = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button(dados == nil ? "Escolher arquivo .rumo" : nome) { escolher = true }
                }
                if dados != nil && lido == nil {
                    Section {
                        SecureField("Senha da cópia", text: $senha)
                        Button(abrindo ? "Abrindo…" : "Abrir cópia") { Task { await abrir() } }
                            .disabled(abrindo || senha.isEmpty)
                    }
                }
                if let erro { Section { Text(erro).foregroundStyle(RumoCor.erro) } }
                if let lido {
                    Section("O que tem na cópia") {
                        LabeledContent("Contas", value: "\(lido.contas.count)")
                        LabeledContent("Lançamentos", value: "\(lido.lancamentos.count)")
                        LabeledContent("Cartões e compras", value: "\(lido.cartoes.count) · \(lido.compras.count)")
                        LabeledContent("Dívidas", value: "\(lido.dividas.count)")
                        LabeledContent("Agenda", value: "\(lido.previsoes.count)")
                    }
                    Section {
                        Button("Substituir os dados do app por esta cópia", role: .destructive) { confirmar = true }
                    } footer: {
                        Text("Tudo o que está no app agora será trocado pela cópia. Dá para desfazer enquanto o app estiver aberto. Se quiser, exporte uma cópia do estado atual antes.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FundoRumo())
            .navigationTitle("Restaurar cópia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() } } }
            .confirmationDialog("Substituir todos os dados do app?", isPresented: $confirmar, titleVisibility: .visible) {
                Button("Substituir", role: .destructive) {
                    if let lido, store.restaurar(lido) { fechar() }
                }
            }
            .sheet(isPresented: $escolher) {
                SeletorArquivo(tipos: [UTType(filenameExtension: "rumo") ?? .data, .data, .json]) { url in
                    escolher = false
                    carregar(url)
                }
            }
        }
        .tint(RumoCor.destaque)
    }

    private func carregar(_ url: URL?) {
        guard let url else { return }
        erro = nil; lido = nil; senha = ""
        let liberado = url.startAccessingSecurityScopedResource()
        defer {
            if liberado { url.stopAccessingSecurityScopedResource() }
            try? FileManager.default.removeItem(at: url)
        }
        let tamanho = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard tamanho <= 50_000_000, let d = try? Data(contentsOf: url) else {
            erro = CopiaSeguranca.Erro.arquivoInvalido.errorDescription
            return
        }
        dados = d
        nome = url.lastPathComponent
    }

    private func abrir() async {
        guard let dados else { return }
        abrindo = true
        defer { abrindo = false }
        let s = senha
        do {
            lido = try await Task.detached(priority: .userInitiated) { try CopiaSeguranca.abrir(dados, senha: s) }.value
            erro = nil
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? CopiaSeguranca.Erro.arquivoInvalido.errorDescription
        }
        senha = ""
    }
}
