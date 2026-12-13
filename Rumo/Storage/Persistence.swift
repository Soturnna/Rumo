import Foundation

/// Onde os dados ficam. No app, o cofre cifrado; nos testes e no modo de
/// exemplo, a memória (nada é gravado).
protocol Persistencia {
    func carregarFinancas() -> DadosFinanceiros?
    func carregarFamilia() -> DadosFamilia?
    func salvar(_ financas: DadosFinanceiros)
    func salvar(_ familia: DadosFamilia)
    func apagarTudo()
}

struct PersistenciaCofre: Persistencia {
    func carregarFinancas() -> DadosFinanceiros? { Vault.load(DadosFinanceiros.self, from: .finance) }
    func carregarFamilia() -> DadosFamilia? { Vault.load(DadosFamilia.self, from: .family) }
    func salvar(_ financas: DadosFinanceiros) { try? Vault.save(financas, in: .finance) }
    func salvar(_ familia: DadosFamilia) { try? Vault.save(familia, in: .family) }
    func apagarTudo() { Vault.destroy() }
}

final class PersistenciaMemoria: Persistencia {
    var financas: DadosFinanceiros?
    var familia: DadosFamilia?

    init(financas: DadosFinanceiros? = nil, familia: DadosFamilia? = nil) {
        self.financas = financas
        self.familia = familia
    }

    func carregarFinancas() -> DadosFinanceiros? { financas }
    func carregarFamilia() -> DadosFamilia? { familia }
    func salvar(_ financas: DadosFinanceiros) { self.financas = financas }
    func salvar(_ familia: DadosFamilia) { self.familia = familia }
    func apagarTudo() { financas = nil; familia = nil }
}

/// Conexão antiga com o banco (Meu Pluggy), que o app não usa mais.
/// Se ainda houver chaves no Keychain, elas são apagadas na abertura.
enum ConexaoAntiga {
    static var existe: Bool {
        KeychainStore.exists(.pluggyClientId) || KeychainStore.exists(.pluggyClientSecret)
            || KeychainStore.exists(.pluggyItemIds)
    }

    static func apagar() {
        KeychainStore.delete(.pluggyClientId)
        KeychainStore.delete(.pluggyClientSecret)
        KeychainStore.delete(.pluggyItemIds)
    }
}
