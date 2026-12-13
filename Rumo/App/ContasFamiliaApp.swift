import PhotosUI
import SwiftUI

// Ponto de entrada antigo, desligado na Etapa 01: o app abre na demonstração (RumoApp).
struct ContasFamiliaApp: App {
    @StateObject private var lock = AppLock()
    @StateObject private var store = FamilyStore()
    @StateObject private var navegacao = Navegacao()
    @StateObject private var assistente = AssistantEngine()
    @Environment(\.scenePhase) private var fase
    @AppStorage(SettingsKey.textSize) private var tamanhoLetra = TextSize.medium.rawValue

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    // Nenhum dado aparece antes do Face ID (nem por um instante).
                    .opacity(lock.isLocked ? 0 : 1)
                if lock.isLocked {
                    LockView()
                }
            }
            .environmentObject(lock)
            .environmentObject(store)
            .environmentObject(navegacao)
            .environmentObject(assistente)
            .dynamicTypeSize((TextSize(rawValue: tamanhoLetra) ?? .medium).dynamicTypeSize)
            .preferredColorScheme(.dark)
            .task { assistente.conectar(store) }
            .onOpenURL { url in
                guard url.isFileURL else { return }
                navegacao.arquivoRecebido = url
                // Com o app bloqueado, a tela de importar só abre depois do Face ID.
                if !lock.isLocked { navegacao.mostrarImportar = true }
            }
            .onChange(of: fase) { _, nova in
                lock.handleScenePhase(nova)
            }
            .onChange(of: lock.isLocked) { _, bloqueado in
                if !bloqueado, navegacao.arquivoRecebido != nil { navegacao.mostrarImportar = true }
            }
        }
    }
}

/// Qual aba está aberta e qual cartão a tela de Gastos mostra.
@MainActor
final class Navegacao: ObservableObject {
    enum Aba: Hashable { case inicio, gastos, assistente, resumo }

    @Published var aba: Aba = .inicio
    @Published var cartaoID: String?
    @Published var mostrarAjustes = false
    @Published var mostrarImportar = false
    /// Arquivo de fatura aberto de fora do app ("Abrir com…").
    @Published var arquivoRecebido: URL?
    /// Prints da fatura mandados pelo Assistente, para a tela de importar ler.
    @Published var printsRecebidos: [PhotosPickerItem] = []

    func abrirGastos(cartaoID: String?) {
        self.cartaoID = cartaoID
        aba = .gastos
    }
}
