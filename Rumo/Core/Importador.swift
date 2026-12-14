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
    /// Fatura (ciclo) em que o item entra.
    var ciclo: Competencia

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
    /// Prints: cada compra vai para a fatura da própria data (não há um mês único).
    var cicloPorItem: Bool = false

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
    /// - OFX/CSV: o arquivo é uma fatura; todos os itens vão para `ciclo`.
    /// - Prints: cada compra vai para a fatura da própria data.
    /// Duas compras iguais no mesmo arquivo são mantidas: a comparação conta quantas já existem.
    static func previa(_ arquivo: FaturaArquivo, hashArquivo: String, cartao: Cartao, ciclo: Competencia,
                       estado: EstadoPessoal) -> PreviaImportacao {
        let repetido = estado.lotes.contains { $0.hashArquivo == hashArquivo && $0.cartaoID == cartao.id && !$0.desfeito }
        let porItem = arquivo.formato == .prints
        let existentesCompras = estado.compras.filter { $0.cartaoID == cartao.id }

        // Quantas vezes cada chave exata já existe no cartão.
        var existentes: [String: Int] = [:]
        for compra in existentesCompras {
            let valor = compra.tipo == .estorno ? -compra.valorTotal : compra.valorTotal
            existentes[chave(dia: compra.dia, valor: valor, descricao: compra.descricao, parcela: compra.parcelaInformada), default: 0] += 1
        }
        var usadasParecidas = Set<UUID>()
        var projetadasPorCiclo: [Competencia: [String: Int]] = [:]

        let itens = arquivo.compras.map { c -> ItemPrevia in
            let dia = DiaCivil(c.data)
            let cicloItem = porItem ? Ciclo.de(dia, cartao: cartao) : ciclo
            var item = ItemPrevia(dia: dia, descricao: c.descricao, valor: c.valorCentavos, parcela: c.parcela,
                                  totalParcelas: c.totalParcelas, situacao: .nova, ciclo: cicloItem)
            if repetido {
                item.situacao = .arquivoRepetido
                return item
            }
            let k = chave(dia: dia, valor: c.valorCentavos, descricao: c.descricao, parcela: c.parcela)
            if let n = existentes[k], n > 0 {
                existentes[k] = n - 1
                item.situacao = .possivelDuplicata("Já existe uma compra igual neste cartão")
                return item
            }
            // Outra fonte (OFX × print) pode trazer a descrição cortada e a data com 1 dia de diferença.
            if let parecida = existentesCompras.first(where: { e in
                !usadasParecidas.contains(e.id)
                    && (e.tipo == .estorno ? -e.valorTotal : e.valorTotal) == c.valorCentavos
                    && abs(e.dia.dias(ate: dia)) <= 1
                    && descricoesCompativeis(e.descricao, c.descricao)
            }) {
                usadasParecidas.insert(parecida.id)
                item.situacao = .possivelDuplicata("Parece com \"\(parecida.descricao)\" de \(parecida.dia.curto)")
                return item
            }
            if c.totalParcelas != nil {
                if projetadasPorCiclo[cicloItem] == nil {
                    var mapa: [String: Int] = [:]
                    for p in estado.itens(cartao: cartao.id, ciclo: cicloItem) where p.de > 1 {
                        mapa["\(p.valor)|\(TextMatch.chave(p.descricao))", default: 0] += 1
                    }
                    projetadasPorCiclo[cicloItem] = mapa
                }
                let kp = "\(c.valorCentavos)|\(TextMatch.chave(c.descricao))"
                if let n = projetadasPorCiclo[cicloItem]?[kp], n > 0 {
                    projetadasPorCiclo[cicloItem]?[kp] = n - 1
                    item.situacao = .possivelDuplicata("Parcela já prevista por uma compra lançada à mão")
                }
            }
            return item
        }
        let cicloPrincipal = porItem ? (maisComum(itens.map(\.ciclo)) ?? ciclo) : ciclo
        return PreviaImportacao(hashArquivo: hashArquivo, formato: arquivo.formato.rawValue, nomeArquivo: arquivo.nomeArquivo,
                                cartaoID: cartao.id, ciclo: cicloPrincipal, itens: itens, arquivoJaImportado: repetido,
                                cicloPorItem: porItem)
    }

    /// "SUPERMERCADO ALMEL" × "Supermercado Almeida Ltda": uma é começo da outra, ou a primeira palavra bate.
    static func descricoesCompativeis(_ a: String, _ b: String) -> Bool {
        let ca = TextMatch.chave(a), cb = TextMatch.chave(b)
        guard !ca.isEmpty, !cb.isEmpty else { return false }
        if ca.hasPrefix(cb) || cb.hasPrefix(ca) { return true }
        let pa = ca.split(separator: " ").first, pb = cb.split(separator: " ").first
        return pa != nil && pa == pb && (pa?.count ?? 0) >= 4
    }

    static func maisComum(_ ciclos: [Competencia]) -> Competencia? {
        var conta: [Competencia: Int] = [:]
        for c in ciclos { conta[c, default: 0] += 1 }
        return conta.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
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
                                          cicloInicial: item.ciclo, categoriaID: nil, origem: .importacao,
                                          loteID: lote.id, parcelaInformada: item.parcela))
        }
        e.lotes.append(lote)
    }
}
