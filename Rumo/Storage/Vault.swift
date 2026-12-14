import Foundation
import CryptoKit

/// Cofre local: arquivos cifrados com AES-GCM.
///
/// Camadas de proteção, de dentro para fora:
/// 1. **AES-GCM com chave aleatória de 256 bits** e nonce novo a cada gravação.
///    A chave fica no Keychain como `WhenUnlockedThisDeviceOnly`, sem sincronizar:
///    nunca vai para backup nem para outro aparelho. O GCM detecta adulteração.
/// 2. **Proteção de Dados "completa" do iOS**: com o iPhone bloqueado, o arquivo fica inacessível.
/// 3. **Fora do backup** do iCloud e do computador.
///
/// Regra de ouro: o cofre NUNCA é apagado nem recriado sozinho. Se existir um arquivo
/// e faltar a chave, ou a abertura falhar, os bytes ficam intactos e o app bloqueia.
enum Vault {
    enum Drawer: String {
        case estado = "rumo-estado.cofre"      // estado pessoal
        case auditLog = "rumo-registro.cofre"  // o que saiu do iPhone (Etapa 18)
    }

    enum Abertura: Equatable {
        case vazio
        case dados(Data)
        case semChave        // existe cofre, mas a chave sumiu do Keychain
        case naoAbriu        // chave errada ou arquivo adulterado/corrompido
    }

    enum VaultError: Error, Equatable {
        case sealFailed
        /// Há um cofre gravado e a chave não está disponível: gravar criaria outra chave
        /// e tornaria o cofre antigo ilegível. Recusado.
        case chaveAusenteComCofreExistente
    }

    /// Pasta do cofre (trocável nos testes).
    static var directoryURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Cofre", isDirectory: true)
    }()

    static func fileURL(_ drawer: Drawer) -> URL {
        directoryURL.appendingPathComponent(drawer.rawValue)
    }

    static func existe(_ drawer: Drawer) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(drawer).path)
    }

    // MARK: Chave

    private static func chaveExistente() -> SymmetricKey? {
        guard let stored = KeychainStore.read(.vaultKey),
              let data = Data(base64Encoded: stored), data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    /// Só cria chave nova se não houver NENHUM cofre gravado.
    private static func chaveParaGravar() throws -> SymmetricKey {
        if let k = chaveExistente() { return k }
        let algumCofre = [Drawer.estado, .auditLog].contains { existe($0) }
        guard !algumCofre else { throw VaultError.chaveAusenteComCofreExistente }
        let nova = SymmetricKey(size: .bits256)
        let raw = nova.withUnsafeBytes { Data($0) }
        try KeychainStore.save(raw.base64EncodedString(), for: .vaultKey)
        return nova
    }

    // MARK: Gravar e ler

    static func gravar(_ plain: Data, em drawer: Drawer) throws {
        // AES.GCM.seal sorteia um nonce novo a cada chamada.
        let sealed = try AES.GCM.seal(plain, using: try chaveParaGravar())
        guard let cipher = sealed.combined else { throw VaultError.sealFailed }

        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var pasta = directoryURL
        var valoresPasta = URLResourceValues()
        valoresPasta.isExcludedFromBackup = true
        try? pasta.setResourceValues(valoresPasta)

        // .atomic: grava num temporário e troca no fim; um corte no meio não estraga o cofre.
        var url = fileURL(drawer)
        try cipher.write(to: url, options: [.atomic, .completeFileProtection])
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        try? url.setResourceValues(valores)
    }

    /// Abre sem nunca apagar nada.
    static func abrir(_ drawer: Drawer) -> Abertura {
        let url = fileURL(drawer)
        guard FileManager.default.fileExists(atPath: url.path) else { return .vazio }
        guard let chave = chaveExistente() else { return .semChave }
        do {
            let cipher = try Data(contentsOf: url)
            let box = try AES.GCM.SealedBox(combined: cipher)
            return .dados(try AES.GCM.open(box, using: chave))
        } catch {
            return .naoAbriu
        }
    }
}

// MARK: - Armazém do estado pessoal

enum MotivoBloqueio: Equatable {
    case semChave
    case naoAbriu
    case versaoDesconhecida(Int)
    case ilegivel

    var titulo: String {
        switch self {
        case .semChave: return "A chave do cofre não está disponível"
        case .naoAbriu: return "Não consegui abrir o cofre"
        case .versaoDesconhecida: return "Cofre de uma versão mais nova do Rumo"
        case .ilegivel: return "O conteúdo do cofre não foi reconhecido"
        }
    }

    var explicacao: String {
        switch self {
        case .semChave:
            return "Seus dados continuam guardados, mas a chave que os abre não foi encontrada neste iPhone. Isso costuma acontecer quando o app é assinado de outro jeito na atualização. Nada foi apagado. Reinstale a versão anterior pelo mesmo assinador ou fale com o Claude antes de qualquer outra ação."
        case .naoAbriu:
            return "O arquivo do cofre existe, mas não abriu com a chave deste iPhone. Nada foi apagado nem substituído."
        case .versaoDesconhecida(let v):
            return "O cofre foi gravado pela versão \(v) do formato, mais nova que esta. Atualize o app. Nada foi alterado."
        case .ilegivel:
            return "O cofre abriu, mas o conteúdo não está no formato esperado. Nada foi apagado."
        }
    }
}

enum CargaEstado: Equatable {
    case novo
    case ok(EstadoPessoal)
    case bloqueado(MotivoBloqueio)
}

protocol ArmazemEstado {
    func carregar() -> CargaEstado
    func salvar(_ estado: EstadoPessoal) throws
}

struct ArmazemCofre: ArmazemEstado {
    func carregar() -> CargaEstado {
        switch Vault.abrir(.estado) {
        case .vazio: return .novo
        case .semChave: return .bloqueado(.semChave)
        case .naoAbriu: return .bloqueado(.naoAbriu)
        case .dados(let plain): return Self.decodificar(plain)
        }
    }

    static func decodificar(_ plain: Data) -> CargaEstado {
        struct SoVersao: Decodable { var versao: Int? }
        guard let v = try? JSONDecoder().decode(SoVersao.self, from: plain) else { return .bloqueado(.ilegivel) }
        let versao = v.versao ?? 1
        guard versao <= EstadoPessoal.versaoAtual else { return .bloqueado(.versaoDesconhecida(versao)) }
        guard let estado = try? JSONDecoder().decode(EstadoPessoal.self, from: plain) else { return .bloqueado(.ilegivel) }
        return .ok(estado)
    }

    func salvar(_ estado: EstadoPessoal) throws {
        try Vault.gravar(try JSONEncoder().encode(estado), em: .estado)
    }
}

/// Para testes e previews: nada sai da memória.
final class ArmazemMemoria: ArmazemEstado {
    var guardado: EstadoPessoal?
    var falharAoSalvar = false
    init(_ inicial: EstadoPessoal? = nil) { guardado = inicial }
    func carregar() -> CargaEstado { guardado.map { .ok($0) } ?? .novo }
    func salvar(_ estado: EstadoPessoal) throws {
        if falharAoSalvar { throw Vault.VaultError.sealFailed }
        guardado = estado
    }
}
