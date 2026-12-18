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
    enum Origem: String, Codable { case manual, previsao, transferencia, pagamentoFatura, pagamentoDivida }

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
    /// Pagamento de dívida que gerou este lançamento.
    var pagamentoDividaID: UUID?

    /// Movimento que não é receita nem despesa de consumo: transferência, fatura paga
    /// e pagamento de dívida (os juros da dívida entram no consumo pelo pagamento).
    var ehInterno: Bool { origem == .transferencia || origem == .pagamentoFatura || origem == .pagamentoDivida }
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
    /// Id do banco (FITID do OFX), quando o arquivo traz. Distingue compras iguais legítimas.
    var idBanco: String?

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

// MARK: - Dívidas ("Devo")

/// Taxa em centésimos de ponto percentual, sem Double: 3,90% ao mês → 390.
struct TaxaMensal: Codable, Hashable, Comparable {
    var centesimos: Int
    static func < (a: TaxaMensal, b: TaxaMensal) -> Bool { a.centesimos < b.centesimos }

    /// "3,9" ou "3,90" → 390. Recusa mais de 2 casas.
    static func ler(_ texto: String) -> TaxaMensal? {
        let t = texto.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        guard let v = Dinheiro.ler(t), v <= 100_00 else { return nil }
        return TaxaMensal(centesimos: v)
    }

    /// "3,90% ao mês"
    var texto: String {
        let p = Dinheiro.partes(centesimos)
        return "\(p.inteiro),\(p.centavos)% ao mês"
    }

    /// Juros de um mês sobre um saldo, arredondando metade para cima, ao centavo.
    func juros(sobre saldo: Int) -> Int {
        guard saldo > 0 else { return 0 }
        let (p, o) = saldo.multipliedReportingOverflow(by: centesimos)
        guard !o else { return Int.max / 2 }
        return (p + 5_000) / 10_000
    }
}

struct Divida: Codable, Identifiable, Hashable {
    enum Tipo: String, Codable, CaseIterable, Identifiable {
        case pessoa, financeira, consignado
        var id: String { rawValue }
        var nome: String {
            switch self {
            case .pessoa: return "Pessoa"
            case .financeira: return "App ou financeira"
            case .consignado: return "Consignado CLT"
            }
        }
        var icone: String {
            switch self {
            case .pessoa: return "person.fill"
            case .financeira: return "iphone"
            case .consignado: return "briefcase.fill"
            }
        }
        var explicacao: String {
            switch self {
            case .pessoa: return "Sem juros, acordo flexível"
            case .financeira: return "Com juros"
            case .consignado: return "Descontado direto do salário"
            }
        }
    }

    var id: UUID = UUID()
    /// Como você chama o credor ("Mãe", "App de crédito"). Fica só no iPhone.
    var credor: String
    var tipo: Tipo
    var valorOriginal: Int?
    /// Saldo devedor informado na data-base (o app desconta os pagamentos depois dela).
    var saldoBase: Int
    var dataBase: DiaCivil
    var parcela: Int?
    var parcelasRestantes: Int?
    /// Dia do mês em que vence (ou é descontada em folha).
    var diaVencimento: Int?
    var primeiroVencimento: DiaCivil?
    /// nil = taxa desconhecida (nunca vira 0% sozinha). Pessoa: normalmente zero.
    var taxa: TaxaMensal?
    var permiteAntecipar: Bool?
    var nota: String?
    var quitada = false
    /// true = você marcou como quitada (um estorno não reabre sozinho). nil = quitação automática.
    var quitadaManual: Bool?
    /// Pagamentos que já estavam refletidos no saldo informado em "Atualizar saldo".
    var pagamentosNaBase: [UUID]?

    var cobrancaEmFolha: Bool { tipo == .consignado }

    /// "sem juros", "3,90% ao mês" ou "taxa não informada" (nunca mostra 0% como se fosse dado do contrato).
    var textoJuros: String {
        guard let taxa else { return tipo == .pessoa ? "sem juros" : "taxa não informada" }
        return taxa.centesimos == 0 ? "sem juros" : taxa.texto
    }
}

/// Um pagamento de dívida. Juros e encargos, quando conhecidos, não abatem o principal.
struct PagamentoDivida: Codable, Identifiable, Hashable {
    enum ModoSalario: String, Codable { case liquido, bruto }

    var id: UUID = UUID()
    var dividaID: UUID
    var dia: DiaCivil
    var valor: Int
    var juros: Int?
    var encargos: Int?
    /// Quanto o saldo diminui. nil = composição desconhecida (saldo fica "a confirmar").
    var amortizacao: Int?
    var contaID: UUID?
    var lancamentoID: UUID?
    /// Desconto em folha (consignado).
    var emFolha = false
    var modoSalario: ModoSalario?
    /// Competência do contracheque, no consignado.
    var competencia: Competencia?
    var estornado = false
    var estornoLancamentoID: UUID?
    /// Conta como a parcela do mês (diminui as parcelas restantes).
    var parcelaIntegral = false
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
    /// Orçamento de consumo do mês. nil = sem orçamento.
    var orcamentoMensal: Int?
    var dividas: [Divida] = []
    var pagamentosDivida: [PagamentoDivida] = []
    /// Etapa 14: meta da mudança e o que foi reservado para ela (alocação, não é gasto nem sai do caixa).
    var meta: MetaMudanca?
    var movimentosMeta: [MovimentoMeta] = []
    /// Etapa 15: o que você decidiu sobre cada achado ("vou cortar", "ignorar") e os limites do detector.
    var decisoesGastos: [String: DecisaoAchado] = [:]
    var limitesGastos: LimitesGastos?
    /// Etapa 18: registro do que tentou sair do iPhone (sem conteúdo nem chave).
    var registrosEnvio: [RegistroEnvio] = []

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
        meta = try c.decodeIfPresent(MetaMudanca.self, forKey: .meta)
        movimentosMeta = try c.decodeIfPresent([MovimentoMeta].self, forKey: .movimentosMeta) ?? []
        decisoesGastos = try c.decodeIfPresent([String: DecisaoAchado].self, forKey: .decisoesGastos) ?? [:]
        limitesGastos = try c.decodeIfPresent(LimitesGastos.self, forKey: .limitesGastos)
        registrosEnvio = try c.decodeIfPresent([RegistroEnvio].self, forKey: .registrosEnvio) ?? []
        orcamentoMensal = try c.decodeIfPresent(Int.self, forKey: .orcamentoMensal)
        dividas = try c.decodeIfPresent([Divida].self, forKey: .dividas) ?? []
        pagamentosDivida = try c.decodeIfPresent([PagamentoDivida].self, forKey: .pagamentosDivida) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case versao, ocultarSaldo, contas, categorias, lancamentos, previsoes, series, cartoes, compras,
             pagamentosFatura, lotes, orcamentoMensal, dividas, pagamentosDivida,
             meta, movimentosMeta, decisoesGastos, limitesGastos, registrosEnvio
    }
}


// MARK: - Meta da mudança (Etapa 14)

struct MetaMudanca: Codable, Hashable {
    /// Caução e primeiros aluguéis.
    var caucao: Int = 0
    var frete: Int = 0
    var moveis: Int = 0
    var reserva: Int = 0
    /// Mês em que você quer se mudar.
    var mesAlvo: Competencia?
    /// Quanto já estava guardado quando a meta foi criada.
    var inicial: Int = 0
    var criadaEm: DiaCivil
    /// Ritmo informado à mão (hipótese), usado só enquanto não há meses completos registrados.
    var ritmoManual: Int?

    var total: Int { caucao + frete + moveis + reserva }
}

struct MovimentoMeta: Codable, Hashable, Identifiable {
    enum Tipo: String, Codable { case aporte, retirada }
    var id: UUID = UUID()
    var tipo: Tipo
    var valor: Int
    var dia: DiaCivil
    var nota: String?
    var assinado: Int { tipo == .aporte ? valor : -valor }
}

// MARK: - Gastos a revisar (Etapa 15)

enum DecisaoAchado: String, Codable, Hashable { case vouCortar, ignorado }

struct LimitesGastos: Codable, Hashable {
    /// "Compra pequena": até este valor.
    var valorPequeno: Int = 2_000
    /// Quantas compras pequenas do mesmo grupo no mês para virar achado.
    var minimoPequenas: Int = 5
    /// Cobranças mensais seguidas para sugerir assinatura.
    var minimoAssinatura: Int = 3
    /// Variação máxima entre cobranças da assinatura (%).
    var variacaoAssinatura: Int = 10
}
