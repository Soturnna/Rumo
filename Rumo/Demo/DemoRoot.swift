import SwiftUI

/// Ponto de entrada. O cofre abre no início; o conteúdo só aparece depois do Face ID.
@main
struct RumoApp: App {
    @StateObject private var store = RumoStore.principal()
    @StateObject private var lock = AppLock()

    init() {
        // Relatório que ficou para trás (app fechado no meio do compartilhamento) é apagado ao abrir.
        CompartilhadorIOS.limpar()
    }

    var body: some Scene {
        WindowGroup {
            RaizRumo()
                .environmentObject(store)
                .environmentObject(lock)
                .preferredColorScheme(.light)
        }
    }
}

/// Camadas: app → cofre bloqueado → Face ID → capa de privacidade (fora de foco).
struct RaizRumo: View {
    @EnvironmentObject private var store: RumoStore
    @EnvironmentObject private var lock: AppLock
    @Environment(\.scenePhase) private var fase

    var body: some View {
        ZStack {
            if let motivo = store.bloqueio {
                TelaCofreBloqueado(motivo: motivo)
            } else {
                DemoRootView()
            }
            if lock.isLocked {
                TelaBloqueio()
                    .transition(.opacity)
            }
            // Fora de foco (app switcher, central de controle): nada fica visível.
            if fase != .active && !lock.isLocked {
                CapaPrivacidade()
            }
        }
        .onChange(of: fase) { _, nova in
            lock.handleScenePhase(nova)
            atualizarCamada()
        }
        .onChange(of: lock.isLocked) { _, _ in atualizarCamada() }
        .onAppear { atualizarCamada() }
        .alert("Atenção", isPresented: Binding(get: { store.erro != nil }, set: { if !$0 { store.erro = nil } })) {
            Button("OK", role: .cancel) { store.erro = nil }
        } message: {
            Text(store.erro ?? "")
        }
    }
}

extension RaizRumo {
    /// Bloqueio e capa também numa janela por cima de folhas e alertas (ver CamadaPrivacidade).
    fileprivate func atualizarCamada() {
        let modo: CamadaPrivacidade.Modo = lock.isLocked ? .bloqueio : (fase != .active ? .capa : .nenhum)
        CamadaPrivacidade.shared.aplicar(modo, lock: lock)
    }
}

/// Os cinco destinos da barra e os três atalhos (Importar, Relatório, Ajustes).
enum DestinoRumo: String, CaseIterable, Identifiable {
    case inicio = "Início"
    case lancamentos = "Lançamentos"
    case devo = "Devo"
    case meta = "Meta"
    case assistente = "Assistente"

    var id: String { rawValue }

    var icone: String {
        switch self {
        case .inicio: return "house.fill"
        case .lancamentos: return "list.bullet.rectangle.portrait.fill"
        case .devo: return "creditcard.fill"
        case .meta: return "flag.checkered"
        case .assistente: return "sparkles"
        }
    }
}

enum AtalhoRumo: String, Identifiable {
    case importar, relatorio, ajustes
    var id: String { rawValue }
}

struct DemoRootView: View {
    @State private var destino: DestinoRumo = .inicio
    @State private var atalho: AtalhoRumo?

    var body: some View {
        ZStack {
            FundoRumo()
            Group {
                switch destino {
                case .inicio: TelaInicio(abrir: { atalho = $0 }, irPara: { destino = $0 })
                case .lancamentos: TelaLancamentos(abrir: { atalho = $0 })
                case .devo: TelaDevo()
                case .meta: TelaMeta()
                case .assistente: TelaAssistente()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    AvisoDesfazer()
                    BarraAbasRumo(destino: $destino)
                }
                .padding(.horizontal, RumoEspaco.margem)
                .padding(.top, RumoEspaco.p)
                .padding(.bottom, 4)
            }
        }
        .tint(RumoCor.destaque)
        .sheet(item: $atalho) { qual in
            ZStack {
                FundoRumo()
                switch qual {
                case .importar: TelaImportar(fechar: { atalho = nil })
                case .relatorio: TelaRelatorio(fechar: { atalho = nil })
                case .ajustes: TelaAjustes(fechar: { atalho = nil })
                }
            }
            .presentationDragIndicator(.visible)
        }
    }
}

/// Barra flutuante de vidro com os cinco destinos.
/// Cinco espaços iguais (nada escapa da barra): ícone com o nome embaixo;
/// o destino aberto ganha o fundo verde.
struct BarraAbasRumo: View {
    @Binding var destino: DestinoRumo
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Environment(\.dynamicTypeSize) private var tamanhoTexto

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DestinoRumo.allCases) { d in
                botao(d)
            }
        }
        .padding(6)
        .vidroClaro(32)
    }

    private func botao(_ d: DestinoRumo) -> some View {
        let ativo = d == destino
        return Button {
            if reduzirMovimento {
                destino = d
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { destino = d }
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: d.icone)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(height: 22)
                if !tamanhoTexto.isAccessibilitySize {
                    // Mesmo peso nos dois estados (a largura não muda ao tocar) e folga
                    // lateral dentro da pílula: "Lançamentos" cabe inteiro em qualquer iPhone.
                    Text(d.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .allowsTightening(true)
                }
            }
            .padding(.horizontal, 5)
            .foregroundStyle(ativo ? Color.white : RumoCor.texto)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                if ativo {
                    RoundedRectangle(cornerRadius: 26, style: .continuous).fill(RumoCor.destaque)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.rawValue)
        .accessibilityAddTraits(ativo ? AccessibilityTraits([.isSelected, .isButton]) : AccessibilityTraits.isButton)
    }
}

/// Rolagem padrão das telas: margens de 20 e espaço no fim para a barra.
struct TelaRolavel<Conteudo: View>: View {
    @ViewBuilder var conteudo: () -> Conteudo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RumoEspaco.m) {
                conteudo()
            }
            .padding(.horizontal, RumoEspaco.margem)
            .padding(.top, RumoEspaco.p)
            .padding(.bottom, RumoEspaco.g)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Cabeçalho das telas abertas por atalho (folhas), com botão Fechar.
struct CabecalhoFolha: View {
    let titulo: String
    let fechar: () -> Void

    var body: some View {
        CabecalhoRumo(titulo: titulo) {
            BotaoRedondo(icone: "xmark", nome: "Fechar", acao: fechar)
        }
        .padding(.top, RumoEspaco.m)
    }
}
