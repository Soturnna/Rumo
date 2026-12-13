import SwiftUI

/// Quatro abas na barra de vidro do sistema (Liquid Glass no iOS 26+).
/// Cada aba tem a própria pilha de navegação; o aviso de Desfazer fica logo
/// acima da barra, em todas.
struct RootView: View {
    @EnvironmentObject private var navegacao: Navegacao
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var lock: AppLock
    @EnvironmentObject private var assistente: AssistantEngine

    var body: some View {
        TabView(selection: $navegacao.aba) {
            // .tabItem funciona no iOS 17; no iOS 26 a barra já vem em Liquid Glass.
            pilha { HomeView() }
                .tabItem { Label("Início", systemImage: "house.fill") }
                .tag(Navegacao.Aba.inicio)
            pilha { ExpensesView() }
                .tabItem { Label("Gastos", systemImage: "creditcard.fill") }
                .tag(Navegacao.Aba.gastos)
            pilha { AssistantView() }
                .tabItem { Label("Assistente", systemImage: "mic.fill") }
                .tag(Navegacao.Aba.assistente)
            pilha { SummaryView() }
                .tabItem { Label("Resumo", systemImage: "person.2.fill") }
                .tag(Navegacao.Aba.resumo)
        }
        .tint(Theme.texto)
        .sheet(isPresented: $navegacao.mostrarAjustes) {
            NavigationStack { SettingsView().tecladoComOK() }
                .environmentObject(store)
                .environmentObject(lock)
                .environmentObject(navegacao)
                .environmentObject(assistente)
        }
        .sheet(isPresented: $navegacao.mostrarImportar) {
            NavigationStack { ImportView().tecladoComOK() }
                .environmentObject(store)
                .environmentObject(navegacao)
        }
    }

    private func pilha<Conteudo: View>(@ViewBuilder _ conteudo: () -> Conteudo) -> some View {
        NavigationStack {
            conteudo()
                .navigationDestination(for: Lancamento.self) { SplitView(lancamento: $0).tecladoComOK() }
                .tecladoComOK()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AvisoDesfazer()
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.avisoDesfazer?.id)
        }
    }
}

/// Tela de bloqueio (Face ID).
struct LockView: View {
    @EnvironmentObject private var lock: AppLock

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.texto)
                .frame(width: 84, height: 84)
                .vidro(42)
            Text("Contas da Família")
                .font(Theme.fonte(.title, peso: .bold))
                .foregroundStyle(Theme.texto)
            if let erro = lock.errorMessage {
                Text(erro)
                    .font(Theme.fonte(.subheadline))
                    .foregroundStyle(Theme.alertaTexto)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            BotaoPrincipal(titulo: "Abrir com Face ID", icone: "faceid") {
                Task { await lock.unlock() }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .padding(20)
        .background { LiquidBackground() }
    }
}
