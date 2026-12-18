import Foundation
import CryptoKit
import CommonCrypto

/// Cópia de segurança cifrada com uma senha sua (independe do iPhone e da assinatura do app).
///
/// - Chave: PBKDF2-SHA256 (600 mil rodadas) da senha + sal aleatório de 16 bytes.
/// - Conteúdo: AES-GCM 256; o cabeçalho (formato, versão, rodadas, sal) é autenticado junto,
///   então qualquer alteração no arquivo é detectada.
/// - Restaurar nunca mexe no cofre antes de tudo ser lido e conferido.
enum CopiaSeguranca {
    static let formato = "rumo-copia"
    static let versao = 1
    static let rodadasPadrao = 600_000
    static let senhaMinima = 8

    enum Erro: LocalizedError, Equatable {
        case senhaCurta, arquivoInvalido, senhaErradaOuAlterado, versaoFutura, falhaInterna
        var errorDescription: String? {
            switch self {
            case .senhaCurta: return "Use uma senha com pelo menos \(CopiaSeguranca.senhaMinima) caracteres."
            case .arquivoInvalido: return "Este arquivo não é uma cópia do Rumo."
            case .senhaErradaOuAlterado: return "Senha errada ou arquivo alterado. Nada foi mudado no app."
            case .versaoFutura: return "Esta cópia é de uma versão mais nova do Rumo. Atualize o app antes de restaurar."
            case .falhaInterna: return "Não consegui criar a cópia. Tente de novo."
            }
        }
    }

    struct Arquivo: Codable {
        var formato: String
        var versao: Int
        var criadaEm: Date
        var rodadas: Int
        var sal: Data
        var dados: Data
    }

    static func nomeArquivo(hoje: DiaCivil = .hoje()) -> String {
        String(format: "Rumo-copia-%04d-%02d-%02d.rumo", hoje.ano, hoje.mes, hoje.dia)
    }

    static func exportar(_ estado: EstadoPessoal, senha: String, rodadas: Int = rodadasPadrao,
                         agora: Date = Date()) throws -> Data {
        guard senha.count >= senhaMinima else { throw Erro.senhaCurta }
        var sal = Data(count: 16)
        let ok = sal.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard ok == errSecSuccess else { throw Erro.falhaInterna }
        let chave = try derivar(senha: senha, sal: sal, rodadas: rodadas)
        let claro = try JSONEncoder().encode(estado)
        let caixa = try AES.GCM.seal(claro, using: chave, authenticating: cabecalho(versao: versao, rodadas: rodadas, sal: sal))
        guard let combinado = caixa.combined else { throw Erro.falhaInterna }
        let arq = Arquivo(formato: formato, versao: versao, criadaEm: agora, rodadas: rodadas, sal: sal, dados: combinado)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(arq)
    }

    /// Lê e confere a cópia. Não grava nada.
    static func abrir(_ dados: Data, senha: String) throws -> EstadoPessoal {
        guard dados.count <= 50_000_000 else { throw Erro.arquivoInvalido }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let arq = try? dec.decode(Arquivo.self, from: dados), arq.formato == formato,
              arq.sal.count == 16, (100_000...5_000_000).contains(arq.rodadas) else { throw Erro.arquivoInvalido }
        guard arq.versao <= versao else { throw Erro.versaoFutura }
        let chave = try derivar(senha: senha, sal: arq.sal, rodadas: arq.rodadas)
        let claro: Data
        do {
            let caixa = try AES.GCM.SealedBox(combined: arq.dados)
            claro = try AES.GCM.open(caixa, using: chave,
                                     authenticating: cabecalho(versao: arq.versao, rodadas: arq.rodadas, sal: arq.sal))
        } catch {
            throw Erro.senhaErradaOuAlterado
        }
        switch ArmazemCofre.decodificar(claro) {
        case .ok(let estado): return estado
        case .bloqueado(.versaoDesconhecida): throw Erro.versaoFutura
        default: throw Erro.arquivoInvalido
        }
    }

    private static func cabecalho(versao: Int, rodadas: Int, sal: Data) -> Data {
        Data("\(formato)|v\(versao)|\(rodadas)|".utf8) + sal
    }

    static func derivar(senha: String, sal: Data, rodadas: Int) throws -> SymmetricKey {
        let senhaBytes = Array(senha.utf8)
        var saida = [UInt8](repeating: 0, count: 32)
        let r = sal.withUnsafeBytes { salPtr in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), senha, senhaBytes.count,
                                 salPtr.bindMemory(to: UInt8.self).baseAddress, sal.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rodadas), &saida, saida.count)
        }
        guard r == kCCSuccess else { throw Erro.falhaInterna }
        return SymmetricKey(data: saida)
    }
}
