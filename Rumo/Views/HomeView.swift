import SwiftUI

/// Início: a fatura do mês, quanto é de cada pessoa e os cartões.
struct HomeView: View {
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var navegacao: Navegacao

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.hoje())
                            .font(Theme.fonte(.subheadline, peso: .semibold))
                            .foregroundStyle(Theme.textoSecundario)
                        Text(saudacao)
                            .font(Theme.fonte(.largeTitle, peso: .bold))
                            .foregroundStyle(Theme.texto)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer()
                    BotaoIcone(icone: "slider.horizontal.3", rotulo: "Ajustes") { navegacao.mostrarAjustes = true }
                }

                TrocaDeMes()

                PainelFatura()

                HStack(spacing: 10) {
                    let pendentes = store.semDono().count
                    if pendentes > 0 {
                        Button { navegacao.abrirGastos(cartaoID: store.semDono().first?.cartaoID) } label: {
                            HStack(spacing: 8) {
                                Text("\(pendentes)")
                                    .font(Theme.fonte(.caption, peso: .bold))
                                    .foregroundStyle(.white)
                                    .frame(minWidth: 24, minHeight: 24)
                                    .background(Circle().fill(Color(hex: "#6D28D9")))
                                Text("Separar gastos")
                            }
                            .font(Theme.fonte(.subheadline, peso: .bold))
                            .foregroundStyle(Theme.principalTexto)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Capsule().fill(Theme.principalFundo))
                            .shadow(color: Theme.roxo.opacity(0.35), radius: 14, y: 6)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Separar \(pendentes) gastos sem dono")
                    } else {
                        BotaoPrincipal(titulo: "Quem me deve") { navegacao.aba = .resumo }
                    }
                    BotaoVidro(titulo: "Importar", icone: "square.and.arrow.down") { navegacao.mostrarImportar = true }
                }

                if store.cartoes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nenhum cartão ainda")
                            .font(Theme.fonte(.headline, peso: .semibold))
                        Text("Exporte a fatura no app do banco (OFX ou CSV) e toque em Importar.")
                            .font(Theme.fonte(.subheadline))
                            .foregroundStyle(Theme.textoSecundario)
                    }
                    .foregroundStyle(Theme.texto)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .vidro(24)
                } else {
                    TituloSecao(texto: "Cartões")
                    PilhaDeCartoes()
                }

                LinhaAtualizacao()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background { LiquidBackground() }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var saudacao: String {
        let hora = BillCycle.calendario.component(.hour, from: Date())
        switch hora {
        case 5..<12: return "Bom dia"
        case 12..<18: return "Boa tarde"
        default: return "Boa noite"
        }
    }
}

/// O total da fatura do mês e uma barra com a parte de cada pessoa.
struct PainelFatura: View {
    @EnvironmentObject private var store: FamilyStore

    private struct Fatia: Identifiable {
        let id: String
        let nome: String
        let cor: Color
        let centavos: Int
    }

    var body: some View {
        let total = store.cartoes.reduce(0) { $0 + store.totalFatura(cartaoID: $1.id) }
        let fatias = fatias(total: total)
        let mes = BillCycle.nome(store.mesSelecionado)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Fatura de \(mes)")
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .foregroundStyle(Theme.textoSecundario)
                Spacer()
                if let selo { selo.seloPequeno() }
            }
            valor(total)
            if total > 0 {
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        ForEach(fatias) { f in
                            Capsule().fill(f.cor)
                                .frame(width: max(4, (geo.size.width - CGFloat(fatias.count - 1) * 3) * CGFloat(f.centavos) / CGFloat(max(total, 1))))
                        }
                    }
                }
                .frame(height: 10)
                .accessibilityHidden(true)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                    ForEach(fatias) { f in
                        HStack(spacing: 6) {
                            Circle().fill(f.cor).frame(width: 8, height: 8)
                            Text("\(f.nome) · \(Fmt.reais(f.centavos))")
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .font(Theme.fonte(.footnote))
                        .foregroundStyle(Theme.texto.opacity(0.9))
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Text("Nenhuma compra nesta fatura.")
                    .font(Theme.fonte(.subheadline))
                    .foregroundStyle(Theme.textoSecundario)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vidro(28)
    }

    private func valor(_ centavos: Int) -> some View {
        let texto = Fmt.reais(centavos)
        let partes = texto.split(separator: ",", maxSplits: 1)
        return (Text(String(partes.first ?? ""))
                + Text(partes.count > 1 ? ",\(partes[1])" : "").font(Theme.fonte(.title2, peso: .bold)).foregroundColor(Theme.textoSecundario))
            .font(.system(size: 44, weight: .bold, design: .default))
            .foregroundStyle(Theme.texto)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .accessibilityLabel(texto)
    }

    private var selo: Text? {
        let aberta = store.mesPadrao()
        if store.mesSelecionado > aberta { return Text("prevista") }
        if store.mesSelecionado == aberta { return Text("aberta") }
        return nil
    }

    private func fatias(total: Int) -> [Fatia] {
        var r: [Fatia] = []
        if let eu = store.titular {
            let v = store.totalTitular()
            if v > 0 { r.append(Fatia(id: "eu", nome: "Você", cor: eu.cor, centavos: v)) }
        }
        for p in store.resumo() where p.totalCentavos > 0 {
            r.append(Fatia(id: p.familiar.id.uuidString, nome: p.familiar.nome, cor: p.familiar.cor, centavos: p.totalCentavos))
        }
        let semDono = total - r.reduce(0) { $0 + $1.centavos }
        if semDono > 0 { r.append(Fatia(id: "sem", nome: "Sem dono", cor: Color.white.opacity(0.28), centavos: semDono)) }
        return r
    }
}

extension Text {
    /// Selo pequeno de vidro ("aberta", "prevista").
    func seloPequeno() -> some View {
        self.font(Theme.fonte(.caption, peso: .bold))
            .foregroundStyle(Theme.alertaTexto)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Theme.alerta.opacity(0.16)))
    }
}

/// Cartões empilhados, como na Carteira: o de cima mostra o total; toque abre os gastos.
struct PilhaDeCartoes: View {
    @EnvironmentObject private var store: FamilyStore
    @EnvironmentObject private var navegacao: Navegacao

    var body: some View {
        let cartoes = store.cartoes
        VStack(spacing: -96) {
            ForEach(Array(cartoes.enumerated()), id: \.element.id) { i, cartao in
                Button { navegacao.abrirGastos(cartaoID: cartao.id) } label: {
                    face(cartao, indice: i)
                }
                .buttonStyle(.plain)
                .zIndex(Double(i))
            }
        }
        .padding(.bottom, 4)
    }

    private func face(_ cartao: Cartao, indice: Int) -> some View {
        let config = store.config(cartao)
        let total = store.totalFatura(cartaoID: cartao.id)
        let semDono = store.semDono(cartaoID: cartao.id).count
        let banco = store.totalDoBanco(cartaoID: cartao.id)
        let cor = Color(hex: config.corHex)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text([config.apelido, cartao.final4].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.fonte(.subheadline, peso: .semibold))
                    .lineLimit(1)
                Spacer()
                if semDono > 0 {
                    Text("\(semDono) sem dono")
                        .font(Theme.fonte(.caption, peso: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.2)))
                } else {
                    Image(systemName: "checkmark.circle.fill").accessibilityLabel("Tudo separado")
                }
            }
            Spacer(minLength: 8)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.reais(total))
                        .font(.system(size: 26, weight: .bold))
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    let linha = [store.vencimento(cartaoID: cartao.id).map { "Vence \(Fmt.data($0))" },
                                 banco.flatMap { $0 != total ? "banco cobrou \(Fmt.reais($0))" : nil }]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !linha.isEmpty {
                        Text(linha)
                            .font(Theme.fonte(.caption))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .opacity(0.85)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold)).opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(cor)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.55)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                )
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.45), radius: 16, y: -6)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre os gastos deste cartão")
    }
}
