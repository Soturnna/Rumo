import SwiftUI

/// Ponto de entrada da Etapa 01: só o protótipo visual, com dados de exemplo.
/// Não abre cofre, rede, sensores nem pede permissões.
@main
struct RumoApp: App {
    var body: some Scene {
        WindowGroup {
            DemoRootView()
                .preferredColorScheme(.light)
        }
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
                BarraAbasRumo(destino: $destino)
                    .padding(.horizontal, RumoEspaco.margem)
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
/// O destino aberto mostra ícone e nome; os outros, só o ícone (com nome no VoiceOver).
struct BarraAbasRumo: View {
    @Binding var destino: DestinoRumo
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Environment(\.dynamicTypeSize) private var tamanhoTexto

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DestinoRumo.allCases) { d in
                botao(d)
            }
        }
        .padding(6)
        .vidroClaro(34)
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
            HStack(spacing: 6) {
                Image(systemName: d.icone)
                    .font(.system(size: 18, weight: .semibold))
                if ativo && !tamanhoTexto.isAccessibilitySize {
                    Text(d.rawValue)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(ativo ? .white : RumoCor.texto)
            .frame(minWidth: 44, minHeight: 48)
            .padding(.horizontal, ativo ? 12 : 4)
            .frame(maxWidth: ativo ? nil : .infinity)
            .background {
                if ativo { Capsule().fill(RumoCor.destaque) }
            }
            .contentShape(Capsule())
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
