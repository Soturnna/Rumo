import Foundation
import ImageIO
import Vision

/// Reconhece o texto de um print com o Vision, no próprio iPhone (nada é enviado).
enum LeitorImagem {
    /// Limite por imagem; um print de tela tem 1 a 4 MB.
    static let limiteBytes = 25_000_000

    static func trechos(de dados: Data) async throws -> [TrechoTexto] {
        guard dados.count <= limiteBytes else { return [] }
        return try await Task.detached(priority: .userInitiated) {
            guard let fonte = CGImageSourceCreateWithData(dados as CFData, nil),
                  let imagem = CGImageSourceCreateImageAtIndex(fonte, 0, nil) else { return [] }
            let pedido = VNRecognizeTextRequest()
            pedido.recognitionLevel = .accurate
            pedido.recognitionLanguages = ["pt-BR"]
            pedido.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: imagem, orientation: .up, options: [:]).perform([pedido])
            let observacoes = pedido.results ?? []
            return observacoes.compactMap { o -> TrechoTexto? in
                guard let texto = o.topCandidates(1).first?.string else { return nil }
                // O Vision mede de baixo para cima; aqui y cresce para baixo.
                let b = o.boundingBox
                return TrechoTexto(texto: texto, x: Double(b.minX), y: Double(1 - b.maxY),
                                   largura: Double(b.width), altura: Double(b.height))
            }
        }.value
    }
}
