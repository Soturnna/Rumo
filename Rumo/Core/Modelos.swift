import Foundation

// MARK: - Contas e categorias

/// Onde o dinheiro está: conta corrente ou carteira (dinheiro vivo).
struct Conta: Codable, Identifiable, Hashable {
    enum Tipo: String, Codable, CaseIterable {
        case corrente, carteira
        var nome: String { self == .corrente ? "Conta corrente" : "Carteira (dinheiro)" }
        var icone: String { self == .corrente ? "building.columns" : "banknote" }
    }

    var id: UUID = UUID()
    var nome: String
    var tipo: Tipo
    /// Saldo no dia em que a conta foi cadastrada. Não é receita.
    var saldoInicial: Int = 0
    var arquivada = false
}

struct Categoria: Codable, Identifiable, Hashable {
    enum Tipo: String, Codable { case gasto, entrada }

    var id: UUID = UUID()
    var nome: String
    var tipo: Tipo
    var icone: String
    var arquivada = false

    static func padrao() -> [Categoria] {
        let gastos: [(String, String)] = [
            ("Mercado", "cart"), ("Alimentação", "fork.knife"), ("Delivery", "takeoutbag.and.cup.and.straw"),
            ("Transporte", "bus"), ("Casa", "house"), ("Contas da casa", "bolt"),
            ("Saúde", "cross.case"), ("Assinaturas", "play.rectangle"), ("Lazer", "gamecontroller"),
            ("Compras", "bag"), ("Educação", "book"), ("Tarifas e juros", "percent"), ("Outros gastos", "ellipsis.circle")
        ]
        let entradas: [(String, String)] = [
            ("Salário", "briefcase"), ("Renda extra", "plus.circle"), ("Reembolso", "arrow.uturn.backward"),
            ("Outras entradas", "ellipsis.circle")
        ]
        return gastos.map { Categoria(nome: $0.0, tipo: .gasto, icone: $0.1) }
            + entradas.map { Categoria(nome: $0.0, tipo: .entrada, icone: $0.1) }
    }
}

// MARK: - Lançamentos (caixa)

enum Direcao: String, Codable, CaseIterable {
    case entrada, saida
    var nome: String { self == .entrada ? "Entrada" : "Gasto" }
}

enum FormaPagamento: String, Codable, CaseIterable, Identifiable {
    case pix, debito, dinheiro, boleto, transferencia, outro
    var id: String { rawValue }
    var nome: String {
        switch self {
        case .pix: return "Pix"
        case .debito: return "Débito"
        case .dinheiro: return "Dinheiro"
        case .boleto: return "Boleto"
        case .transferencia: return "Transferência"
        case .outro: return "Outro"
        }
    }
}

/// Dinheiro que efetivamente entrou ou saiu de uma conta. Valor sempre positivo;
/// o sentido está em `direcao`.
struct Lancamento: Codable, Identifiable, Hashable {
    enum Origem: String, Codable { case manual, previsao, transferencia, pagamentoFatura }

    var id: UUID = UUID()
    var direcao: Direcao
    var valor: Int
    var dia: DiaCivil
    var contaID: UUID
    var forma: FormaPagamento
    var categoriaID: UUID?
    var descricao: String
    var nota: String?
    var origem: Origem = .manual
    /// As duas pontas de uma transferência compartilham este id.
    var transferenciaID: UUID?
    /// Previsão que este lançamento efetivou (no máximo um por previsão).
    var previsaoID: UUID?
    /// Pagamento de fatura que gerou este lançamento.
    var pagamentoFaturaID: UUID?

    /// Movimento interno: não é receita nem despesa.
    var ehInterno: Bool { origem == .transferencia || origem == .pagamentoFatura }
    var assinado: Int { direcao == .entrada ? valor : -valor }
}

// MARK: - Agenda (previsões)

/// Algo combinado para uma data: não mexe no caixa até ser efetivado.
struct Previsao: Codable, Identifiable, Hashable {
    enum Estado: String, Codable { case pendente, efetivada, cancelada }

    var id: UUID = UUID()
    var direcao: Direcao
    var valor: Int
    var dia: DiaCivil
    var descricao: String
    var contaID: UUID?
    var categoriaID: UUID?
    var estado: Estado = .pendente
    var lancamentoID: UUID?
    /// Repetição mensal: a mesma série tem no máximo uma previsão por competência.
    var serieID: UUID?
    var competencia: Competencia { dia.competencia }
}

/// Repetição mensal ancorada num dia (31 vira o último dia em meses mais curtos).
struct SerieMensal: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var diaAncora: Int
    var inicio: Competencia
    var fim: Competencia?
    var direcao: Direcao
    var valor: Int
    var descricao: String
    var contaID: UUID?
    var categoriaID: UUID?
    var encerrada = false
}

// MARK: - Cartões

struct Cartao: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    /// Só o apelido ("Roxinho"). O app nunca guarda o número do cartão.
    var apelido: String
    /// Dia em que a fatura fecha. A compra feita NO dia do fechamento entra na fatura que fecha.
    var diaFechamento: Int
    /// Dia do vencimento, sempre depois do fechamento (se for menor, é no mês seguinte).
    var diaVencimento: Int
    var arquivado = false
}

/// Uma compra no cartão (à vista ou parcelada) ou um estorno.
struct CompraCartao: Codable, Identifiable, Hashable {
    enum Tipo: String, Codable { case compra, estorno }
    enum Origem: String, Codable { case manual, importacao }

    var id: UUID = UUID()
    var cartaoID: UUID
    var tipo: Tipo = .compra
    var dia: DiaCivil
    var descricao: String
    /// Valor total (positivo). Num estorno, o valor devolvido.
    var valorTotal: Int
    var parcelas: Int = 1
    /// Ciclo (fatura) da primeira parcela. Pode ser movido pela pessoa.
    var cicloInicial: Competencia
    var categoriaID: UUID?
    /// Estorno ligado à compra de origem, quando se sabe qual é.
    var compraOrigemID: UUID?
    var origem: Origem = .manual
    var loteID: UUID?
    /// Para arquivos que trazem só uma parcela ("3/10"): qual parcela esta linha é.
    var parcelaInformada: Int?

    /// Valor de cada parcela; as primeiras levam os centavos que sobram.
    var valoresParcelas: [Int] { Dinheiro.dividir(valorTotal, em: max(parcelas, 1)) }
}

/// Pagamento (parcial ou total) de uma fatura: baixa caixa e obrigação, não é consumo.
struct PagamentoFatura: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var cartaoID: UUID
    var ciclo: Competencia
    var valor: Int
    var dia: DiaCivil
    var contaID: UUID
    var lancamentoID: UUID
}

// MARK: - Importação

/// Um arquivo importado: dá para desfazer só o que ele trouxe.
struct LoteImportacao: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var hashArquivo: String
    var cartaoID: UUID
    var ciclo: Competencia
    var importadoEm: Date
    var formato: String
    var quantidade: Int
    var totalLiquido: Int
    var desfeito = false
}

// MARK: - O estado inteiro (o que vai para o cofre)

struct EstadoPessoal: Codable, Equatable {
    static let versaoAtual = 1

    var versao: Int = EstadoPessoal.versaoAtual
    /// Preferência que fica no cofre (serve de marcador para testar atualizações).
    var ocultarSaldo = false
    var contas: [Conta] = []
    var categorias: [Categoria] = Categoria.padrao()
    var lancamentos: [Lancamento] = []
    var previsoes: [Previsao] = []
    var series: [SerieMensal] = []
    var cartoes: [Cartao] = []
    var compras: [CompraCartao] = []
    var pagamentosFatura: [PagamentoFatura] = []
    var lotes: [LoteImportacao] = []

    init() {}

    // Campos ausentes (cofre gravado por versão anterior) viram o padrão, sem perder o resto.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        versao = try c.decodeIfPresent(Int.self, forKey: .versao) ?? 1
        ocultarSaldo = try c.decodeIfPresent(Bool.self, forKey: .ocultarSaldo) ?? false
        contas = try c.decodeIfPresent([Conta].self, forKey: .contas) ?? []
        categorias = try c.decodeIfPresent([Categoria].self, forKey: .categorias) ?? Categoria.padrao()
        lancamentos = try c.decodeIfPresent([Lancamento].self, forKey: .lancamentos) ?? []
        previsoes = try c.decodeIfPresent([Previsao].self, forKey: .previsoes) ?? []
        series = try c.decodeIfPresent([SerieMensal].self, forKey: .series) ?? []
        cartoes = try c.decodeIfPresent([Cartao].self, forKey: .cartoes) ?? []
        compras = try c.decodeIfPresent([CompraCartao].self, forKey: .compras) ?? []
        pagamentosFatura = try c.decodeIfPresent([PagamentoFatura].self, forKey: .pagamentosFatura) ?? []
        lotes = try c.decodeIfPresent([LoteImportacao].self, forKey: .lotes) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case versao, ocultarSaldo, contas, categorias, lancamentos, previsoes, series, cartoes, compras,
             pagamentosFatura, lotes
    }
}
