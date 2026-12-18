import Foundation
import SwiftUI

/// Erros que a pessoa vê (sempre em português, sem detalhes técnicos).
enum ErroRumo: LocalizedError, Equatable {
    case cofreBloqueado
    case naoSalvou
    case valorInvalido
    case semConta
    case contasIguais
    case naoEncontrado
    case jaEfetivada

    var errorDescription: String? {
        switch self {
        case .cofreBloqueado: return "O cofre está bloqueado. Nada pode ser gravado agora."
        case .naoSalvou: return "Não consegui gravar no cofre. Nada foi alterado."
        case .valorInvalido: return "Confira o valor."
        case .semConta: return "Escolha uma conta."
        case .contasIguais: return "Escolha duas contas diferentes."
        case .naoEncontrado: return "Esse item não existe mais."
        case .jaEfetivada: return "Esse compromisso já foi registrado."
        }
    }
}

/// Dono do estado. Toda mudança passa por `aplicar`: copia, muda, valida, grava no cofre
/// e só então publica. Se a gravação falhar, nada muda. Cada mudança pode ser desfeita.
@MainActor
final class RumoStore: ObservableObject {
    @Published private(set) var estado = EstadoPessoal()
    @Published private(set) var bloqueio: MotivoBloqueio?
    /// Última ação que dá para desfazer (aparece no aviso com o botão Desfazer).
    @Published private(set) var ultimaAcao: String?
    @Published var erro: String?
    /// Muda a cada gravação: uma proposta do assistente feita antes de uma mudança fica velha.
    @Published private(set) var versaoEstado = 0

    private let armazem: ArmazemEstado
    private var pilhaDesfazer: [(descricao: String, antes: EstadoPessoal)] = []
    private let hoje: () -> DiaCivil

    init(armazem: ArmazemEstado, hoje: @escaping () -> DiaCivil = { .hoje() }) {
        self.armazem = armazem
        self.hoje = hoje
        switch armazem.carregar() {
        case .novo: estado = EstadoPessoal()
        case .ok(let e): estado = e
        case .bloqueado(let motivo): bloqueio = motivo
        }
        if bloqueio == nil { completarSeriesSilencioso() }
    }

    static func principal() -> RumoStore {
        if ModoTesteUI.ativo { return RumoStore(armazem: ArmazemMemoria(ModoTesteUI.estado())) }
        return RumoStore(armazem: ArmazemCofre())
    }

    // MARK: Núcleo

    @discardableResult
    func aplicar(_ descricao: String, desfazivel: Bool = true, _ mudanca: (inout EstadoPessoal) throws -> Void) -> Bool {
        guard bloqueio == nil else { erro = ErroRumo.cofreBloqueado.errorDescription; return false }
        var novo = estado
        do {
            try mudanca(&novo)
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? ErroRumo.naoSalvou.errorDescription
            return false
        }
        guard novo != estado else { return true }
        do {
            try armazem.salvar(novo)
        } catch {
            erro = ErroRumo.naoSalvou.errorDescription
            return false
        }
        if desfazivel {
            pilhaDesfazer.append((descricao, estado))
            if pilhaDesfazer.count > 30 { pilhaDesfazer.removeFirst() }
            ultimaAcao = descricao
        }
        estado = novo
        versaoEstado += 1
        return true
    }

    var podeDesfazer: Bool { !pilhaDesfazer.isEmpty }

    func desfazer() {
        guard let ultimo = pilhaDesfazer.last, bloqueio == nil else { return }
        // Desfazer volta os dados, não as preferências de privacidade (o saldo oculto continua oculto).
        var restaurado = ultimo.antes
        restaurado.ocultarSaldo = estado.ocultarSaldo
        do {
            try armazem.salvar(restaurado)
        } catch {
            erro = ErroRumo.naoSalvou.errorDescription
            return
        }
        pilhaDesfazer.removeLast()
        estado = restaurado
        versaoEstado += 1
        ultimaAcao = nil
    }

    func esquecerAviso() { ultimaAcao = nil }

    // MARK: Preferências

    func definirOcultarSaldo(_ valor: Bool) {
        aplicar(valor ? "Saldo oculto" : "Saldo visível", desfazivel: false) { $0.ocultarSaldo = valor }
    }

    // MARK: Contas

    func salvarConta(_ conta: Conta) {
        aplicar("Conta \(conta.nome) salva") { e in
            guard !conta.nome.trimmingCharacters(in: .whitespaces).isEmpty else { throw ErroRumo.valorInvalido }
            if let i = e.contas.firstIndex(where: { $0.id == conta.id }) { e.contas[i] = conta } else { e.contas.append(conta) }
        }
    }

    // MARK: Categorias

    func salvarCategoria(_ categoria: Categoria) {
        aplicar("Categoria \(categoria.nome) salva") { e in
            let nome = categoria.nome.trimmingCharacters(in: .whitespaces)
            guard !nome.isEmpty else { throw ErroRumo.valorInvalido }
            var c = categoria
            c.nome = nome
            // Renomear mantém o id: os lançamentos continuam ligados.
            if let i = e.categorias.firstIndex(where: { $0.id == c.id }) { e.categorias[i] = c } else { e.categorias.append(c) }
        }
    }

    // MARK: Lançamentos

    func salvarLancamento(_ l: Lancamento) {
        aplicar(l.direcao == .entrada ? "Entrada registrada" : "Gasto registrado") { e in
            guard l.valor > 0, l.valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            guard e.conta(l.contaID) != nil else { throw ErroRumo.semConta }
            if let i = e.lancamentos.firstIndex(where: { $0.id == l.id }) {
                var atualizado = l
                // A origem e os vínculos não mudam pela edição.
                let antigo = e.lancamentos[i]
                atualizado.origem = antigo.origem
                atualizado.transferenciaID = antigo.transferenciaID
                atualizado.previsaoID = antigo.previsaoID
                atualizado.pagamentoFaturaID = antigo.pagamentoFaturaID
                e.lancamentos[i] = atualizado
            } else {
                e.lancamentos.append(l)
            }
        }
    }

    func excluirLancamento(_ id: UUID) {
        aplicar("Lançamento excluído") { e in
            guard let l = e.lancamentos.first(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            if let t = l.transferenciaID {
                e.lancamentos.removeAll { $0.transferenciaID == t }
            } else if let p = l.pagamentoFaturaID {
                e.lancamentos.removeAll { $0.id == id }
                e.pagamentosFatura.removeAll { $0.id == p }
            } else if let p = l.pagamentoDividaID {
                // Excluir o lançamento de um pagamento de dívida = o mesmo estorno da tela Devo.
                e.lancamentos.removeAll { $0.id == id }
                try? Self.estornar(&e, pagamento: p)
            } else {
                e.lancamentos.removeAll { $0.id == id }
            }
            // Se veio de uma previsão, ela volta a ficar pendente.
            if let p = l.previsaoID, let i = e.previsoes.firstIndex(where: { $0.id == p }) {
                e.previsoes[i].estado = .pendente
                e.previsoes[i].lancamentoID = nil
            }
        }
    }

    /// Transferência entre contas próprias: duas pontas gravadas juntas, fora de receitas e despesas.
    func transferir(de origem: UUID, para destino: UUID, valor: Int, dia: DiaCivil, nota: String? = nil) {
        aplicar("Transferência registrada") { e in
            guard valor > 0, valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            guard origem != destino else { throw ErroRumo.contasIguais }
            guard let a = e.conta(origem), let b = e.conta(destino) else { throw ErroRumo.semConta }
            let t = UUID()
            e.lancamentos.append(Lancamento(direcao: .saida, valor: valor, dia: dia, contaID: a.id, forma: .transferencia,
                                            categoriaID: nil, descricao: "Para \(b.nome)", nota: nota,
                                            origem: .transferencia, transferenciaID: t))
            e.lancamentos.append(Lancamento(direcao: .entrada, valor: valor, dia: dia, contaID: b.id, forma: .transferencia,
                                            categoriaID: nil, descricao: "De \(a.nome)", nota: nota,
                                            origem: .transferencia, transferenciaID: t))
        }
    }

    // MARK: Agenda

    func salvarPrevisao(_ p: Previsao) {
        aplicar("Compromisso agendado") { e in
            guard p.valor > 0, p.valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            if let i = e.previsoes.firstIndex(where: { $0.id == p.id }) {
                guard e.previsoes[i].estado == .pendente else { throw ErroRumo.jaEfetivada }
                e.previsoes[i] = p
            } else {
                e.previsoes.append(p)
            }
        }
    }

    func criarSerie(_ s: SerieMensal) {
        aplicar("Compromisso mensal criado") { e in
            guard s.valor > 0, s.valor <= Dinheiro.maximo, (1...31).contains(s.diaAncora) else { throw ErroRumo.valorInvalido }
            e.series.append(s)
            Self.completarSeries(&e, hoje: hoje())
        }
    }

    func encerrarSerie(_ id: UUID) {
        aplicar("Repetição encerrada") { e in
            guard let i = e.series.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            e.series[i].encerrada = true
            let d = hoje()
            // Pendentes futuras da série são canceladas; as passadas ficam para você decidir.
            for j in e.previsoes.indices where e.previsoes[j].serieID == id && e.previsoes[j].estado == .pendente && e.previsoes[j].dia > d {
                e.previsoes[j].estado = .cancelada
            }
        }
    }

    /// Registra o que de fato aconteceu: cria o lançamento com o valor e a data reais.
    /// Chamar duas vezes não duplica.
    @discardableResult
    func efetivar(_ previsaoID: UUID, valor: Int, dia: DiaCivil, contaID: UUID, forma: FormaPagamento) -> Bool {
        if let p = estado.previsoes.first(where: { $0.id == previsaoID }), p.estado == .efetivada { return true }
        return aplicar("Compromisso registrado") { e in
            guard let i = e.previsoes.firstIndex(where: { $0.id == previsaoID }) else { throw ErroRumo.naoEncontrado }
            guard e.previsoes[i].estado == .pendente else { throw ErroRumo.jaEfetivada }
            guard valor > 0, valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            guard e.conta(contaID) != nil else { throw ErroRumo.semConta }
            let p = e.previsoes[i]
            let l = Lancamento(direcao: p.direcao, valor: valor, dia: dia, contaID: contaID, forma: forma,
                               categoriaID: p.categoriaID, descricao: p.descricao, origem: .previsao, previsaoID: p.id)
            e.lancamentos.append(l)
            e.previsoes[i].estado = .efetivada
            e.previsoes[i].lancamentoID = l.id
        }
    }

    func cancelarPrevisao(_ id: UUID) {
        aplicar("Compromisso cancelado") { e in
            guard let i = e.previsoes.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            guard e.previsoes[i].estado == .pendente else { throw ErroRumo.jaEfetivada }
            e.previsoes[i].estado = .cancelada
        }
    }

    private func completarSeriesSilencioso() {
        var copia = estado
        Self.completarSeries(&copia, hoje: hoje())
        guard copia != estado else { return }
        if (try? armazem.salvar(copia)) != nil {
            estado = copia
        } else {
            erro = "Não consegui atualizar a agenda das contas que se repetem. Seus dados estão intactos; abra o app de novo."
        }
    }

    /// Garante uma previsão por série e competência, do início até 12 meses à frente.
    /// Canceladas não voltam: a chave (série, competência) continua ocupada.
    static func completarSeries(_ e: inout EstadoPessoal, hoje: DiaCivil) {
        let limite = hoje.competencia.deslocar(12)
        for s in e.series where !s.encerrada {
            var c = s.inicio
            let fim = min(s.fim ?? limite, limite)
            while c <= fim {
                let existe = e.previsoes.contains { $0.serieID == s.id && $0.competencia == c }
                if !existe {
                    e.previsoes.append(Previsao(direcao: s.direcao, valor: s.valor, dia: c.dia(s.diaAncora),
                                                descricao: s.descricao, contaID: s.contaID, categoriaID: s.categoriaID,
                                                serieID: s.id))
                }
                c = c.deslocar(1)
            }
        }
    }

    // MARK: Cartões

    func salvarCartao(_ c: Cartao) {
        aplicar("Cartão \(c.apelido) salvo") { e in
            guard !c.apelido.trimmingCharacters(in: .whitespaces).isEmpty,
                  (1...31).contains(c.diaFechamento), (1...31).contains(c.diaVencimento) else { throw ErroRumo.valorInvalido }
            if let i = e.cartoes.firstIndex(where: { $0.id == c.id }) { e.cartoes[i] = c } else { e.cartoes.append(c) }
        }
    }

    func salvarCompra(_ compra: CompraCartao) {
        aplicar(compra.tipo == .estorno ? "Estorno registrado" : "Compra no cartão registrada") { e in
            guard compra.valorTotal > 0, compra.valorTotal <= Dinheiro.maximo,
                  (1...48).contains(compra.parcelas) else { throw ErroRumo.valorInvalido }
            guard e.cartao(compra.cartaoID) != nil else { throw ErroRumo.naoEncontrado }
            if let i = e.compras.firstIndex(where: { $0.id == compra.id }) { e.compras[i] = compra } else { e.compras.append(compra) }
        }
    }

    func excluirCompra(_ id: UUID) {
        aplicar("Compra excluída") { e in
            guard e.compras.contains(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            e.compras.removeAll { $0.id == id }
        }
    }

    /// Move a compra para outro ciclo (quando o banco lançou numa fatura diferente).
    func moverCompra(_ id: UUID, para ciclo: Competencia) {
        aplicar("Compra movida para \(ciclo.nome)") { e in
            guard let i = e.compras.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            e.compras[i].cicloInicial = ciclo
        }
    }

    /// Pagar a fatura: o dinheiro sai da conta, a obrigação diminui, e nada vira consumo de novo.
    func pagarFatura(cartaoID: UUID, ciclo: Competencia, valor: Int, dia: DiaCivil, contaID: UUID) {
        aplicar("Pagamento da fatura registrado") { e in
            guard valor > 0, valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            guard let cartao = e.cartao(cartaoID) else { throw ErroRumo.naoEncontrado }
            guard e.conta(contaID) != nil else { throw ErroRumo.semConta }
            let pagamentoID = UUID()
            let l = Lancamento(direcao: .saida, valor: valor, dia: dia, contaID: contaID, forma: .boleto, categoriaID: nil,
                               descricao: "Fatura \(cartao.apelido) · \(ciclo.curto)", origem: .pagamentoFatura,
                               pagamentoFaturaID: pagamentoID)
            e.lancamentos.append(l)
            e.pagamentosFatura.append(PagamentoFatura(id: pagamentoID, cartaoID: cartaoID, ciclo: ciclo, valor: valor,
                                                      dia: dia, contaID: contaID, lancamentoID: l.id))
        }
    }

    // MARK: Orçamento

    func definirOrcamento(_ valor: Int?) {
        aplicar(valor == nil ? "Orçamento removido" : "Orçamento definido") { e in
            if let valor { guard valor > 0, valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido } }
            e.orcamentoMensal = valor
        }
    }

    // MARK: Dívidas

    func salvarDivida(_ d: Divida) {
        aplicar("Dívida \(d.credor) salva") { e in
            guard !d.credor.trimmingCharacters(in: .whitespaces).isEmpty, d.saldoBase >= 0, d.saldoBase <= Dinheiro.maximo
            else { throw ErroRumo.valorInvalido }
            if let p = d.parcela { guard p > 0, p <= Dinheiro.maximo else { throw ErroRumo.valorInvalido } }
            if let r = d.parcelasRestantes { guard (0...600).contains(r) else { throw ErroRumo.valorInvalido } }
            if let i = e.dividas.firstIndex(where: { $0.id == d.id }) { e.dividas[i] = d } else { e.dividas.append(d) }
        }
    }

    /// Saldo atualizado (do app do credor): vira a nova base. Os pagamentos já feitos ficam no histórico
    /// e "dentro" da base; o prazo não volta atrás (as parcelas pagas continuam descontadas).
    /// Um pagamento registrado depois, mesmo no mesmo dia, conta normalmente.
    func atualizarSaldo(divida id: UUID, saldo: Int, dia: DiaCivil) {
        aplicar("Saldo da dívida atualizado") { e in
            guard saldo >= 0, saldo <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            guard let i = e.dividas.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            let d = e.dividas[i]
            let s = e.situacao(d, hoje: dia)
            let naBase = Set(d.pagamentosNaBase ?? [])
            let pagasIntegrais = e.pagamentosDivida.filter {
                $0.dividaID == id && !$0.estornado && $0.dia >= d.dataBase && !naBase.contains($0.id) && $0.parcelaIntegral
            }.count
            if let r = s.parcelasRestantes { e.dividas[i].parcelasRestantes = r }
            if pagasIntegrais > 0, let p = d.primeiroVencimento {
                e.dividas[i].primeiroVencimento = p.competencia.deslocar(pagasIntegrais).dia(d.diaVencimento ?? p.dia)
            }
            e.dividas[i].pagamentosNaBase = e.pagamentosDivida.filter { $0.dividaID == id && !$0.estornado }.map(\.id)
            e.dividas[i].saldoBase = saldo
            e.dividas[i].dataBase = dia
            if saldo == 0 { e.dividas[i].quitada = true; e.dividas[i].quitadaManual = nil }
        }
    }

    // MARK: Assistente (Etapa 17) · ExecutorPropostas

    /// Propostas já executadas nesta sessão (o segundo toque não duplica).
    private var propostasExecutadas = Set<UUID>()

    /// Único caminho do assistente para gravar: comando tipado, ID único, versão do estado e validação local.
    /// Tudo numa mutação atômica (aplicar), desfazível.
    func executar(_ p: PropostaAssistente) -> ResultadoExecucao {
        if propostasExecutadas.contains(p.id) { return .jaFeito }
        guard p.versaoEstado == versaoEstado else { return .desatualizada }
        let faltam = p.pendencias(estado)
        guard faltam.isEmpty else { return .incompleta(faltam) }
        let ok: Bool
        let descricao: String
        switch p.tipo {
        case .lancamento(let direcao):
            let l = Lancamento(direcao: direcao, valor: p.valor!, dia: p.dia!, contaID: p.contaID!, forma: p.forma!,
                               categoriaID: p.categoriaID, descricao: p.descricao)
            descricao = direcao == .entrada ? "Entrada registrada" : "Gasto registrado"
            ok = aplicar(descricao) { e in
                guard l.valor > 0, l.valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
                guard e.conta(l.contaID) != nil else { throw ErroRumo.semConta }
                e.lancamentos.append(l)
            }
        case .previsao(let direcao):
            let prev = Previsao(direcao: direcao, valor: p.valor!, dia: p.dia!, descricao: p.descricao.isEmpty ? "Agendado" : p.descricao,
                                contaID: p.contaID, categoriaID: p.categoriaID)
            descricao = "Compromisso agendado"
            ok = aplicar(descricao) { e in
                guard prev.valor > 0, prev.valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
                e.previsoes.append(prev)
            }
        case .recategorizar:
            descricao = "Categoria alterada"
            ok = recategorizar(lancamentos: p.alvos, para: p.categoriaID!)
        }
        guard ok else { return .falhou(erro ?? "Não foi possível gravar.") }
        propostasExecutadas.insert(p.id)
        return .feito(descricao)
    }

    // MARK: Registro de envios (Etapa 18)

    /// Grava o registro ANTES de qualquer saída. Falhou? A saída não acontece (retorna false).
    /// Não entra no Desfazer (é histórico de privacidade).
    @discardableResult
    func registrarEnvio(_ canal: RegistroEnvio.Canal, escopo: String, _ resultado: RegistroEnvio.Resultado) -> Bool {
        let escopoLimpo = String(escopo.filter { $0.isNumber || $0 == "-" }.prefix(10))
        return aplicar("Registro de envio", desfazivel: false) { e in
            e.registrosEnvio.append(RegistroEnvio(quando: Date(), canal: canal, escopo: escopoLimpo, resultado: resultado))
            if e.registrosEnvio.count > 200 { e.registrosEnvio.removeFirst(e.registrosEnvio.count - 200) }
        }
    }

    // MARK: Meta da mudança (Etapa 14)

    func salvarMeta(_ meta: MetaMudanca) {
        aplicar("Meta da mudança salva") { e in
            for v in [meta.caucao, meta.frete, meta.moveis, meta.reserva, meta.inicial] {
                guard v >= 0, v <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            }
            if let r = meta.ritmoManual { guard abs(r) <= Dinheiro.maximo else { throw ErroRumo.valorInvalido } }
            guard meta.total > 0 else { throw ErroRumo.valorInvalido }
            e.meta = meta
        }
    }

    /// Aporte = reservar parte do saldo que já existe (não é gasto, não sai do caixa). Retirada desfaz a reserva.
    func movimentarMeta(_ tipo: MovimentoMeta.Tipo, valor: Int, dia: DiaCivil, nota: String? = nil) {
        aplicar(tipo == .aporte ? "Valor reservado para a mudança" : "Valor tirado da reserva") { e in
            guard e.meta != nil else { throw ErroRumo.naoEncontrado }
            guard valor > 0, valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            if tipo == .retirada { guard valor <= e.reservadoMeta else { throw ErroRumo.valorInvalido } }
            e.movimentosMeta.append(MovimentoMeta(tipo: tipo, valor: valor, dia: dia, nota: nota))
        }
    }

    func excluirMovimentoMeta(_ id: UUID) {
        aplicar("Movimento da meta excluído") { e in
            guard e.movimentosMeta.contains(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            e.movimentosMeta.removeAll { $0.id == id }
        }
    }

    // MARK: Gastos a revisar (Etapa 15)

    func decidirAchado(_ id: String, _ decisao: DecisaoAchado?) {
        aplicar(decisao == .ignorado ? "Achado ignorado" : decisao == .vouCortar ? "Marcado para cortar" : "Achado reaberto") { e in
            e.decisoesGastos[id] = decisao
        }
    }

    func salvarLimitesGastos(_ l: LimitesGastos) {
        aplicar("Limites dos achados salvos") { e in
            guard l.valorPequeno > 0, l.minimoPequenas >= 2, l.minimoAssinatura >= 2, (0...100).contains(l.variacaoAssinatura)
            else { throw ErroRumo.valorInvalido }
            e.limitesGastos = l
        }
    }

    /// Recategoriza lançamentos e compras de uma vez (uma ação só para desfazer).
    @discardableResult
    func recategorizar(lancamentos: [UUID], compras: [UUID] = [], para categoria: UUID) -> Bool {
        aplicar("Categoria alterada") { e in
            guard e.categoria(categoria) != nil else { throw ErroRumo.naoEncontrado }
            for id in lancamentos {
                guard let i = e.lancamentos.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
                e.lancamentos[i].categoriaID = categoria
            }
            for id in compras {
                guard let i = e.compras.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
                e.compras[i].categoriaID = categoria
            }
        }
    }

    /// Substitui tudo pelo conteúdo de uma cópia de segurança (dá para desfazer enquanto o app estiver aberto).
    @discardableResult
    func restaurar(_ novo: EstadoPessoal) -> Bool {
        aplicar("Cópia restaurada") { e in
            guard novo.versao <= EstadoPessoal.versaoAtual else { throw ErroRumo.valorInvalido }
            e = novo
        }
    }

    func marcarQuitada(_ id: UUID, _ quitada: Bool) {
        aplicar(quitada ? "Dívida marcada como quitada" : "Dívida reaberta") { e in
            guard let i = e.dividas.firstIndex(where: { $0.id == id }) else { throw ErroRumo.naoEncontrado }
            e.dividas[i].quitada = quitada
            e.dividas[i].quitadaManual = quitada ? true : nil
        }
    }

    /// Registra um pagamento uma única vez (o id vem da prévia: repetir o gesto não duplica).
    /// - Em folha, salário líquido: nada sai do caixa (já veio descontado).
    /// - Em folha, salário bruto: sai do caixa, porque a entrada foi lançada antes do desconto.
    /// - Fora da folha: sai da conta escolhida.
    @discardableResult
    func registrarPagamento(id: UUID, divida dividaID: UUID, previa: PreviaPagamento, dia: DiaCivil, contaID: UUID?,
                            emFolha: Bool, modo: PagamentoDivida.ModoSalario?, competencia: Competencia?) -> Bool {
        if estado.pagamentosDivida.contains(where: { $0.id == id }) { return true }
        return aplicar("Pagamento registrado") { e in
            guard let d = e.divida(dividaID) else { throw ErroRumo.naoEncontrado }
            guard previa.valor > 0, previa.valor <= Dinheiro.maximo else { throw ErroRumo.valorInvalido }
            let saiDoCaixa = !emFolha || modo == .bruto
            if saiDoCaixa { guard let contaID, e.conta(contaID) != nil else { throw ErroRumo.semConta } }
            var pag = PagamentoDivida(id: id, dividaID: dividaID, dia: dia, valor: previa.valor, juros: previa.juros,
                                      encargos: previa.encargos, amortizacao: previa.amortizacao,
                                      contaID: saiDoCaixa ? contaID : nil, emFolha: emFolha, modoSalario: emFolha ? modo : nil,
                                      competencia: emFolha ? (competencia ?? dia.competencia) : nil,
                                      parcelaIntegral: previa.parcelaIntegral)
            if saiDoCaixa, let contaID {
                let l = Lancamento(direcao: .saida, valor: previa.valor, dia: dia, contaID: contaID,
                                   forma: emFolha ? .outro : .pix, categoriaID: nil,
                                   descricao: emFolha ? "Consignado (desconto em folha) · \(d.credor)" : "Parcela · \(d.credor)",
                                   origem: .pagamentoDivida, pagamentoDividaID: id)
                e.lancamentos.append(l)
                pag.lancamentoID = l.id
            }
            e.pagamentosDivida.append(pag)
            // Quitação reconciliada: saldo zerado com composição conhecida.
            let s = e.situacao(d)
            if s.saldo == 0 && !s.saldoAConfirmar, let i = e.dividas.firstIndex(where: { $0.id == d.id }) {
                e.dividas[i].quitada = true
                e.dividas[i].quitadaManual = nil
            }
        }
    }

    /// Estorno: o pagamento fica no histórico marcado como estornado; o dinheiro volta para a conta.
    func estornarPagamento(_ id: UUID) {
        aplicar("Pagamento estornado") { e in try Self.estornar(&e, pagamento: id) }
    }

    /// Única regra de estorno (tela Devo e exclusão do lançamento): devolve o dinheiro,
    /// e reabre a dívida se ela tinha sido quitada automaticamente e voltou a ter saldo.
    static func estornar(_ e: inout EstadoPessoal, pagamento id: UUID) throws {
        guard let i = e.pagamentosDivida.firstIndex(where: { $0.id == id }), !e.pagamentosDivida[i].estornado
        else { throw ErroRumo.naoEncontrado }
        e.pagamentosDivida[i].estornado = true
        if let lid = e.pagamentosDivida[i].lancamentoID {
            e.lancamentos.removeAll { $0.id == lid }
            e.pagamentosDivida[i].lancamentoID = nil
        }
        let did = e.pagamentosDivida[i].dividaID
        if let j = e.dividas.firstIndex(where: { $0.id == did }), e.dividas[j].quitada, e.dividas[j].quitadaManual != true {
            let s = e.situacao(e.dividas[j])
            e.dividas[j].quitada = s.saldo == 0 && !s.saldoAConfirmar
        }
    }

    // MARK: Importação

    func confirmarImportacao(_ previa: PreviaImportacao, selecionados: Set<UUID>) -> Bool {
        aplicar("Fatura importada (\(selecionados.count) itens)") { e in
            try Importador.aplicar(previa, selecionados: selecionados, em: &e)
        }
    }

    func desfazerLote(_ id: UUID) {
        aplicar("Importação desfeita") { e in
            guard let i = e.lotes.firstIndex(where: { $0.id == id }), !e.lotes[i].desfeito else { throw ErroRumo.naoEncontrado }
            e.compras.removeAll { $0.loteID == id }
            e.lotes[i].desfeito = true
        }
    }
}
