import SwiftUI

extension Color {
    /// Cor a partir de "#RRGGBB". Texto inválido vira cinza.
    init(hex: String) {
        let limpo = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var valor: UInt64 = 0
        guard limpo.count == 6, Scanner(string: limpo).scanHexInt64(&valor) else {
            self = .gray
            return
        }
        self = Color(red: Double((valor >> 16) & 0xFF) / 255,
                     green: Double((valor >> 8) & 0xFF) / 255,
                     blue: Double(valor & 0xFF) / 255)
    }
}

// MARK: - Paleta "vidro fosco claro"

/// Cores do Rumo. Contrastes medidos sobre o fundo #EFF5EF e sobre o vidro claro:
/// texto 13,9:1 · secundário 6,6:1 · destaque 6,4:1 · apagado 4,6:1.
enum RumoCor {
    static let fundo = Color(hex: "#EFF5EF")
    static let luzLilas = Color(hex: "#DED5F8")
    static let luzPessego = Color(hex: "#FFDCCD")
    static let luzVerde = Color(hex: "#BDE8C9")

    static let texto = Color(hex: "#10291F")
    static let secundario = Color(hex: "#46594F")
    /// Parte "apagada" dos números (R$, centavos). Legível, mas em segundo plano.
    static let apagado = Color(hex: "#66766D")
    static let destaque = Color(hex: "#17683D")
    static let destaqueClaro = Color(hex: "#D9EEDD")
    /// Cartão verde: escuro o bastante para texto branco (≥ 5:1); o brilho lima fica só no canto.
    static let verdeCartaoTopo = Color(hex: "#2E7D47")
    static let brilhoLima = Color(hex: "#C9E8A6")
    static let verdeCartaoBase = Color(hex: "#155B35")

    static let alerta = Color(hex: "#8A4B00")
    static let alertaFundo = Color(hex: "#FCEBD2")
    static let erro = Color(hex: "#A1262E")
    static let erroFundo = Color(hex: "#F9DEDF")

    /// Vidro sem transparência (Reduzir transparência ligado).
    static let vidroOpaco = Color(hex: "#FBFDFB")
    static let bordaOpaca = Color(hex: "#C9D6CD")
}

/// Espaçamentos: ritmo de 8, margem lateral de 20.
enum RumoEspaco {
    static let margem: CGFloat = 20
    static let p: CGFloat = 8
    static let m: CGFloat = 16
    static let g: CGFloat = 24
}

// MARK: - Fundo

/// Fundo claro com três luzes difusas: lilás no alto, pêssego no meio e verde embaixo.
/// Não usa sensores. Deriva bem devagar e fica parado com "Reduzir movimento".
struct FundoRumo: View {
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduzirMovimento)) { contexto in
            let t = reduzirMovimento ? 0 : contexto.date.timeIntervalSinceReferenceDate
            Canvas { g, tela in
                g.addFilter(.blur(radius: 70))
                desenhar(&g, tela: tela, cor: RumoCor.luzLilas, cx: 0.75, cy: 0.08, w: 1.1, h: 0.38, a: t * 0.05)
                desenhar(&g, tela: tela, cor: RumoCor.luzPessego, cx: 0.20, cy: 0.50, w: 0.95, h: 0.32, a: t * 0.04 + 2)
                desenhar(&g, tela: tela, cor: RumoCor.luzVerde, cx: 0.65, cy: 0.95, w: 1.1, h: 0.36, a: t * 0.045 + 4)
            }
        }
        .background(RumoCor.fundo)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func desenhar(_ g: inout GraphicsContext, tela: CGSize, cor: Color,
                          cx: Double, cy: Double, w: Double, h: Double, a: Double) {
        let largura = tela.width * w
        let altura = tela.height * h
        let x = tela.width * cx + sin(a) * 18 - largura / 2
        let y = tela.height * cy + cos(a * 0.8) * 22 - altura / 2
        g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: largura, height: altura)), with: .color(cor))
    }
}

// MARK: - Vidro fosco claro

/// Material claro do iOS 17 com véu branco, borda branca fina e sombra suave.
/// Com "Reduzir transparência" ou "Aumentar contraste", vira cartão opaco com borda visível.
struct VidroClaro: ViewModifier {
    var raio: CGFloat = 28

    @Environment(\.accessibilityReduceTransparency) private var semTransparencia
    @Environment(\.colorSchemeContrast) private var contraste

    func body(content: Content) -> some View {
        let forma = RoundedRectangle(cornerRadius: raio, style: .continuous)
        if semTransparencia || contraste == .increased {
            content
                .background(forma.fill(RumoCor.vidroOpaco))
                .overlay(forma.stroke(RumoCor.bordaOpaca, lineWidth: 1))
        } else {
            content
                .background(.ultraThinMaterial, in: forma)
                .background(forma.fill(Color.white.opacity(0.45)))
                .overlay(
                    forma.stroke(
                        LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.35)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
                )
                .shadow(color: Color(hex: "#3B5446").opacity(0.10), radius: 18, y: 8)
        }
    }
}

extension View {
    func vidroClaro(_ raio: CGFloat = 28) -> some View { modifier(VidroClaro(raio: raio)) }

    /// Cartão padrão: vidro com respiro interno de 20.
    func cartaoRumo(_ raio: CGFloat = 28) -> some View {
        self.padding(RumoEspaco.margem)
            .frame(maxWidth: .infinity, alignment: .leading)
            .vidroClaro(raio)
    }
}

// MARK: - Dinheiro de exemplo

/// Formata centavos em pt-BR sem Double: 184050 → ("1.840", "50").
enum DinheiroDemo {
    static func partes(_ centavos: Int) -> (inteiro: String, centavos: String) {
        let absoluto = centavos.magnitude
        let reais = absoluto / 100
        let resto = absoluto % 100
        var texto = String(reais)
        var agrupado = ""
        while texto.count > 3 {
            agrupado = "." + String(texto.suffix(3)) + agrupado
            texto = String(texto.dropLast(3))
        }
        agrupado = texto + agrupado
        let cent = resto < 10 ? "0\(resto)" : "\(resto)"
        return (agrupado, cent)
    }

    static func texto(_ centavos: Int, sinal: Bool = false) -> String {
        let p = partes(centavos)
        let prefixo = centavos < 0 ? "−" : (sinal && centavos > 0 ? "+" : "")
        return "\(prefixo)R$ \(p.inteiro),\(p.centavos)"
    }
}

/// Valor grande e fino: "R$" e centavos em cinza legível, dígitos monoespaçados.
struct ValorGrande: View {
    let centavos: Int
    var oculto: Bool = false
    var tamanho: CGFloat = 50

    @ScaledMetric(relativeTo: .largeTitle) private var escala: CGFloat = 1

    var body: some View {
        let p = DinheiroDemo.partes(centavos)
        Group {
            if oculto {
                Text("R$ ").foregroundStyle(RumoCor.apagado)
                + Text("••••").foregroundStyle(RumoCor.texto)
            } else {
                // Negativo: o valor inteiro em vermelho (sinal, reais e centavos), sem tons misturados.
                let negativo = centavos < 0
                Text(negativo ? "−R$ " : "R$ ").foregroundStyle(negativo ? RumoCor.erro : RumoCor.apagado)
                + Text(p.inteiro).foregroundStyle(negativo ? RumoCor.erro : RumoCor.texto)
                + Text(",\(p.centavos)").foregroundStyle(negativo ? RumoCor.erro : RumoCor.apagado)
            }
        }
        .font(.system(size: tamanho * escala, weight: .light).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(oculto ? "Valor oculto" : Dinheiro.texto(centavos))
    }
}

// MARK: - Componentes

/// Título de tela: grande, à esquerda, com espaço para botões à direita.
struct CabecalhoRumo<Direita: View>: View {
    let titulo: String
    var subtitulo: String?
    @ViewBuilder var direita: () -> Direita

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(RumoCor.texto)
                    .accessibilityAddTraits(.isHeader)
                if let subtitulo {
                    Text(subtitulo)
                        .font(.subheadline)
                        .foregroundStyle(RumoCor.secundario)
                }
            }
            Spacer(minLength: 8)
            direita()
        }
    }
}

extension CabecalhoRumo where Direita == EmptyView {
    init(titulo: String, subtitulo: String? = nil) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        self.direita = { EmptyView() }
    }
}

/// Botão redondo de vidro só com ícone (44 pt), sempre com nome para o VoiceOver.
struct BotaoRedondo: View {
    let icone: String
    let nome: String
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Image(systemName: icone)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(RumoCor.texto)
                .frame(width: 48, height: 48)
                .vidroClaro(24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nome)
    }
}

/// Botão em pílula: cheio (verde ou escuro) ou de vidro.
struct BotaoPilula: View {
    enum Estilo { case verde, escuro, vidro }
    let titulo: String
    var icone: String?
    var estilo: Estilo = .verde
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 8) {
                if let icone { Image(systemName: icone).font(.body.weight(.semibold)) }
                Text(titulo).font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 16)
            .foregroundStyle(estilo == .vidro ? RumoCor.texto : .white)
            .background {
                switch estilo {
                case .verde: Capsule().fill(RumoCor.destaque)
                case .escuro: Capsule().fill(RumoCor.texto)
                case .vidro: Color.clear
                }
            }
            .modifier(VidroSeNecessario(ativo: estilo == .vidro))
        }
        .buttonStyle(.plain)
    }
}

private struct VidroSeNecessario: ViewModifier {
    let ativo: Bool
    func body(content: Content) -> some View {
        if ativo { content.vidroClaro(26) } else { content }
    }
}

/// Filtro em pílula. Selecionado: verde-escuro com texto branco.
struct PilulaFiltro: View {
    let titulo: String
    let selecionado: Bool
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Text(titulo)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .foregroundStyle(selecionado ? .white : RumoCor.texto)
                .background {
                    if selecionado { Capsule().fill(RumoCor.texto) }
                }
                .modifier(VidroSeNecessario(ativo: !selecionado))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selecionado ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

/// Ícone dentro de um quadrado arredondado claro, como nas listas da referência.
struct IconeLista: View {
    let icone: String
    var cor: Color = RumoCor.destaque
    var fundo: Color = .white.opacity(0.85)

    var body: some View {
        Image(systemName: icone)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(cor)
            .frame(width: 44, height: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(fundo))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(RumoCor.bordaOpaca.opacity(0.6), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Selo pequeno de "Exemplo" para deixar claro que nada é real nesta etapa.
struct SeloExemplo: View {
    var body: some View {
        Text("Exemplo")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(RumoCor.alerta)
            .background(Capsule().fill(RumoCor.alertaFundo))
            .accessibilityLabel("Dados de exemplo")
    }
}

/// Título de seção dentro de uma tela.
struct TituloSecaoRumo: View {
    let titulo: String
    var detalhe: String?

    var body: some View {
        HStack {
            Text(titulo)
                .font(.headline)
                .foregroundStyle(RumoCor.texto)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let detalhe {
                Text(detalhe).font(.subheadline).foregroundStyle(RumoCor.secundario)
            }
        }
        .padding(.top, 8)
    }
}

/// Barra de progresso fina (orçamento, meta).
struct BarraRumo: View {
    let fracao: Double
    var cor: Color = RumoCor.texto
    var trilho: Color = Color.white.opacity(0.55)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(trilho)
                Capsule().fill(cor).frame(width: geo.size.width * min(max(fracao, 0), 1))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Deslizar para confirmar

/// Trilho fosco com puxador verde. Nesta etapa só demonstra o gesto: nada é gravado.
struct TrilhoDeslizar: View {
    let titulo: String
    var textoConcluido = "Demonstração: nada foi registrado"
    var dicaAcessibilidade = "Demonstração. Deslize ou use a ação para ver o gesto; nada é registrado."
    var aoConcluir: () -> Void = {}

    @State private var deslocamento: CGFloat = 0
    @State private var concluido = false
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    private let puxador: CGFloat = 60

    var body: some View {
        GeometryReader { geo in
            let limite = max(geo.size.width - puxador - 8, 1)
            ZStack(alignment: .leading) {
                Text(concluido ? textoConcluido : titulo)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RumoCor.secundario)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, puxador)
                Circle()
                    .fill(RumoCor.destaque)
                    .overlay(Image(systemName: concluido ? "checkmark" : "arrow.right")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white))
                    .shadow(color: RumoCor.destaque.opacity(0.35), radius: 10, y: 4)
                    .frame(width: puxador, height: puxador)
                    .padding(.leading, 4)
                    .offset(x: deslocamento)
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                guard !concluido else { return }
                                deslocamento = min(max(v.translation.width, 0), limite)
                            }
                            .onEnded { _ in
                                if deslocamento >= limite * 0.92 {
                                    concluir()
                                } else {
                                    voltar()
                                }
                            }
                    )
            }
            .frame(height: 68)
            .vidroClaro(34)
        }
        .frame(height: 68)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo)
        .accessibilityHint(dicaAcessibilidade)
        .accessibilityAction(named: "Confirmar") { concluir() }
    }

    private func concluir() {
        concluido = true
        aoConcluir()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            concluido = false
            voltar()
        }
    }

    private func voltar() {
        if reduzirMovimento {
            deslocamento = 0
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { deslocamento = 0 }
        }
    }
}

// MARK: - Estado vazio

/// Cartão de "ainda não há nada aqui", dizendo quando o recurso chega.
struct EstadoVazioRumo: View {
    let icone: String
    let titulo: String
    let texto: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icone)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(RumoCor.secundario)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.white.opacity(0.8)))
                .accessibilityHidden(true)
            Text(titulo)
                .font(.headline)
                .foregroundStyle(RumoCor.texto)
                .multilineTextAlignment(.center)
            Text(texto)
                .font(.subheadline)
                .foregroundStyle(RumoCor.secundario)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .cartaoRumo()
        .accessibilityElement(children: .combine)
    }
}

/// Recurso que ainda não existe: aparece apagado e não reage ao toque.
struct Desligado: ViewModifier {
    let ativo: Bool
    func body(content: Content) -> some View {
        content
            .disabled(ativo)
            .opacity(ativo ? 0.45 : 1)
            .accessibilityHint(ativo ? "Ainda não disponível" : "")
    }
}

extension View {
    func desligado(_ ativo: Bool = true) -> some View { modifier(Desligado(ativo: ativo)) }
}
