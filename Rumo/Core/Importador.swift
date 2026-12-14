import Foundation
import CryptoKit

/// Uma linha da prévia de importação.
struct ItemPrevia: Identifiable, Hashable {
    enum Situacao: Hashable {
        case nova
        /// Já existe uma compra igual neste cartão (data, valor, descrição e parcela).
        case possivelDuplicata(String)
        /// O mesmo arquivo já foi importado antes.
        case arquivoRepetido
    }

    var id = UUID()
    var dia: DiaCivil
    var descricao: String
    /// Positivo = compra; negativo = estorno.
    var valor: Int
    var parcela: Int?
    var totalParcelas: Int?
    var situacao: Situacao

    var ehEstorno: Bool { valor < 0 }
    var marcadoPorPadrao: Bool { situacao == .nova }
    var rotuloParcela: String? {
        guard let parcela, let totalParcelas else { return nil }
        return "\(parcela)/\(totalParcelas)"
    }
}

/// O que vai entrar, antes de confirmar. Nada é gravado até `Importador.aplicar`.
struct PreviaImportacao: Hashable {
    var hashArquivo: String
    var formato: String
    var nomeArquivo: String
    var cartaoID: UUID
    var ciclo: Competencia
    var itens: [ItemPrevia]
    var arquivoJaImportado: Bool

    var totalCompras: Int { itens.filter { !$0.ehEstorno }.reduce(0) { $0 + $1.valor } }
    var totalEstornos: Int { itens.filter(\.ehEstorno).reduce(0) { $0 - $1.valor } }
    var liquido: Int { itens.reduce(0) { $0 + $1.valor } }

    func liquido(_ selecionados: Set<UUID>) -> Int {
        itens.filter { selecionados.contains($0.id) }.reduce(0) { $0 + $1.valor }
    }
}

enum Importador {
    static func hash(_ dados: Data) -> String {
        SHA256.hash(data: dados).map { String(format: "%02x", $0) }.joined()
    }

    /// Chave de comparação: dia, valor, descrição sem acento/números e parcela.
    static func chave(dia: DiaCivil, valor: Int, descricao: String, parcela: Int?) -> String {
        "\(dia)|\(valor)|\(TextMatch.chave(descricao))|\(parcela ?? 0)"
    }

    /// Monta a prévia comparando com o que já existe no cartão escolhido.
    /// Duas compras iguais no mesmo arquivo são mantidas: a comparação conta quantas já existem.
    static func previa(_ arquivo: FaturaArquivo, hashArquivo: String, cartao: Cartao, ciclo: Competencia,
                       estado: EstadoPessoal) -> PreviaImportacao {
        let repetido = estado.lotes.contains { $0.hashArquivo == hashArquivo && $0.cartaoID == cartao.id && !$0.desfeito }

        // Quantas vezes cada chave já existe no cartão (compras e parcelas já projetadas neste ciclo).
        var existentes: [String: Int] = [:]
        for compra in estado.compras where compra.cartaoID == cartao.id {
            let valor = compra.tipo == .estorno ? -compra.valorTotal : compra.valorTotal
            let parcela = compra.parcelaInformada
            existentes[chave(dia: compra.dia, valor: valor, descricao: compra.descricao, parcela: parcela), default: 0] += 1
        }
        // Parcelas de compras lançadas à mão que caem neste ciclo.
        var projetadas: [String: Int] = [:]
        for item in estado.itens(cartao: cartao.id, ciclo: ciclo) where item.de > 1 {
            projetadas["\(item.valor)|\(TextMatch.chave(item.descricao))", default: 0] += 1
        }

        let itens = arquivo.compras.map { c -> ItemPrevia in
            let dia = DiaCivil(c.data)
            var item = ItemPrevia(dia: dia, descricao: c.descricao, valor: c.valorCentavos, parcela: c.parcela,
                                  totalParcelas: c.totalParcelas, situacao: .nova)
            if repetido {
                item.situacao = .arquivoRepetido
                return item
            }
            let k = chave(dia: dia, valor: c.valorCentavos, descricao: c.descricao, parcela: c.parcela)
            if let n = existentes[k], n > 0 {
                existentes[k] = n - 1
                item.situacao = .possivelDuplicata("Já existe uma compra igual neste cartão")
            } else if c.totalParcelas != nil {
                let kp = "\(c.valorCentavos)|\(TextMatch.chave(c.descricao))"
                if let n = projetadas[kp], n > 0 {
                    projetadas[kp] = n - 1
                    item.situacao = .possivelDuplicata("Parcela já prevista por uma compra lançada à mão")
                }
            }
            return item
        }
        return PreviaImportacao(hashArquivo: hashArquivo, formato: arquivo.formato.rawValue, nomeArquivo: arquivo.nomeArquivo,
                                cartaoID: cartao.id, ciclo: ciclo, itens: itens, arquivoJaImportado: repetido)
    }

    /// Grava os itens escolhidos como um lote (tudo ou nada; dá para desfazer só o lote).
    static func aplicar(_ previa: PreviaImportacao, selecionados: Set<UUID>, em e: inout EstadoPessoal) throws {
        guard e.cartao(previa.cartaoID) != nil else { throw ErroRumo.naoEncontrado }
        let escolhidos = previa.itens.filter { selecionados.contains($0.id) }
        guard !escolhidos.isEmpty else { throw ErroRumo.valorInvalido }
        let lote = LoteImportacao(hashArquivo: previa.hashArquivo, cartaoID: previa.cartaoID, ciclo: previa.ciclo,
                                  importadoEm: Date(), formato: previa.formato, quantidade: escolhidos.count,
                                  totalLiquido: escolhidos.reduce(0) { $0 + $1.valor })
        for item in escolhidos {
            guard item.valor != 0, abs(item.valor) <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            var descricao = item.descricao
            if let r = item.rotuloParcela { descricao += " \(r)" }
            // Cada linha da fatura vira um item deste ciclo; uma parcela "3/10" entra só como ela mesma.
            e.compras.append(CompraCartao(cartaoID: previa.cartaoID, tipo: item.ehEstorno ? .estorno : .compra,
                                          dia: item.dia, descricao: descricao, valorTotal: abs(item.valor), parcelas: 1,
                                          cicloInicial: previa.ciclo, categoriaID: nil, origem: .importacao,
                                          loteID: lote.id, parcelaInformada: item.parcela))
        }
        e.lotes.append(lote)
    }
}
