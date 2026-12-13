import SwiftUI
import CoreMotion

/// Inclinação do iPhone, suavizada, de -1 a 1 em cada eixo.
/// Só a direção da gravidade é lida; nada é guardado nem enviado.
@MainActor
final class InclinacaoDoAparelho: ObservableObject {
    /// Um só sensor para o app inteiro (a Apple recomenda um CMMotionManager por app).
    static let compartilhada = InclinacaoDoAparelho()

    @Published private(set) var x: Double = 0
    @Published private(set) var y: Double = 0
    private let manager = CMMotionManager()
    private var usuarios = 0

    func ligar() {
        usuarios += 1
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] movimento, _ in
            guard let self, let g = movimento?.gravity else { return }
            // Média móvel: o fundo acompanha a mão sem tremer.
            self.x = self.x * 0.88 + max(-1, min(1, g.x * 1.6)) * 0.12
            self.y = self.y * 0.88 + max(-1, min(1, (g.y + 0.6) * 1.6)) * 0.12
        }
    }

    func desligar() {
        usuarios = max(0, usuarios - 1)
        if usuarios == 0 { manager.stopDeviceMotionUpdates() }
    }

    /// Para tudo (app em segundo plano), sem mexer na contagem de telas.
    func pausar() { manager.stopDeviceMotionUpdates() }

    func retomar() {
        guard usuarios > 0, manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        usuarios -= 1
        ligar()
    }
}

/// Fundo escuro "líquido": luzes roxa, azul e rosa: manchas desfocadas que mudam de forma devagar e se
/// deslocam quando o iPhone inclina (cada mancha numa profundidade).
/// Com "Reduzir movimento" ligado no iPhone, o fundo fica parado.
struct LiquidBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Environment(\.scenePhase) private var fase
    @ObservedObject private var inclinacao = InclinacaoDoAparelho.compartilhada
    @State private var ligado = false

    private struct Mancha {
        let cor: Color
        let centro: CGPoint      // posição base (0–1 da tela)
        let tamanho: CGSize      // fração da largura da tela
        let velocidade: Double
        let fase: Double
        let profundidade: Double // quanto anda com a inclinação
    }

    private let manchas: [Mancha] = [
        Mancha(cor: Theme.manchas[0], centro: CGPoint(x: 0.85, y: 0.06), tamanho: CGSize(width: 0.95, height: 0.42), velocidade: 0.10, fase: 0.0, profundidade: 60),
        Mancha(cor: Theme.manchas[1], centro: CGPoint(x: 0.05, y: 0.52), tamanho: CGSize(width: 0.75, height: 0.34), velocidade: 0.08, fase: 1.7, profundidade: -70),
        Mancha(cor: Theme.manchas[2], centro: CGPoint(x: 0.90, y: 0.95), tamanho: CGSize(width: 0.70, height: 0.30), velocidade: 0.09, fase: 3.1, profundidade: 45),
        Mancha(cor: Theme.manchas[3], centro: CGPoint(x: 0.30, y: 0.98), tamanho: CGSize(width: 0.60, height: 0.22), velocidade: 0.12, fase: 4.4, profundidade: -50)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduzirMovimento)) { contexto in
            let t = reduzirMovimento ? 0 : contexto.date.timeIntervalSinceReferenceDate
            Canvas { g, tela in
                g.addFilter(.blur(radius: 80))
                g.opacity = 0.6
                for m in manchas {
                    let a = t * m.velocidade + m.fase
                    // Deriva lenta + inclinação do aparelho.
                    let dx = sin(a) * 30 + inclinacao.x * m.profundidade
                    let dy = cos(a * 0.8) * 34 + inclinacao.y * m.profundidade
                    // "Respira": largura e altura mudam fora de fase, como líquido.
                    let w = tela.width * m.tamanho.width * (1 + 0.12 * sin(a * 1.3))
                    let h = tela.height * m.tamanho.height * (1 + 0.12 * cos(a * 1.1))
                    let x = tela.width * m.centro.x + dx - w / 2
                    let y = tela.height * m.centro.y + dy - h / 2
                    g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(m.cor))
                }
            }
        }
        .background(Theme.fundo)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear { atualizarSensor() }
        .onDisappear { if ligado { ligado = false; inclinacao.desligar() } }
        .onChange(of: fase) { _, nova in
            if nova == .active { inclinacao.retomar() } else { inclinacao.pausar() }
        }
        .onChange(of: reduzirMovimento) { _, _ in atualizarSensor() }
    }

    private func atualizarSensor() {
        if reduzirMovimento, ligado {
            ligado = false
            inclinacao.desligar()
        } else if !reduzirMovimento, !ligado {
            ligado = true
            inclinacao.ligar()
        }
    }
}
