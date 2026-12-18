# Progresso do Rumo

Fora do target do app. Uma linha por etapa. Sem dados pessoais.

Repositório público desde 13/12/2026 (minutos do Actions). Origem: snapshot de `Soturnna/ContasFamilia` @ `6f3686f96a4bc7aefa46508257f0a96e3cc5c049` (sem histórico, sem segredos).

| Etapa | Situação | Última evidência | Pendência | Próxima ação |
|---|---|---|---|---|
| 01 · Protótipo visual das oito telas | Aprovada | Release `rumo-build-2-2` (`06daf10`), SHA-256 `143BE745…E390A` | — | — |
| 02 · Isolar o app pessoal | Aprovada | Release `rumo-build-4-1` (`9e60b60`), SHA-256 `07F33E5E…462E` | — | — |
| 03 · Cofre e bloqueio | Aprovada | Release `rumo-build-6-1` (`1e9b043`), SHA-256 `C3F42E76…E745` | — | — |
| 04 · Caixa e lançamentos manuais | Aprovada | Release `rumo-build-6-1` (`1e9b043`), SHA-256 `C3F42E76…E745` | — | — |
| 05 · Agenda de compromissos | Aprovada | Release `rumo-build-6-1` (`1e9b043`), SHA-256 `C3F42E76…E745` | — | — |
| 06 · Cartões e parcelas | Aprovada | Release `rumo-build-6-1` (`1e9b043`), SHA-256 `C3F42E76…E745` | — | — |
| 07 · Importação OFX e CSV | Aprovada | Release `rumo-build-6-1` (`1e9b043`), SHA-256 `C3F42E76…E745` | — | — |
| 08 · Fatura por prints | Em validação (lote 08–12) | Maestro e testes no Actions; teste no iPhone em 17/12 (build 7) | Validar com o build mais recente | Marcos testar no iPhone |
| 09 · Orçamento e painel | Em validação (lote 08–12) | idem | idem | idem |
| 10 · Devo e os três contratos | Em validação (lote 08–12) | idem | idem | idem |
| 11 · Registrar parcelas e consignado | Em validação (lote 08–12) | idem | idem | idem |
| 12 · Dívida por imagem | Em validação (lote 08–12) | idem | idem | idem |
| A1 · Correções da auditoria de 17/12 | Em validação | Testes `AuditoriaTests` no Actions | Teste no iPhone (privacidade das folhas, cópia de segurança) | Marcos testar no iPhone |
| 13 · Comparar estratégias | Em validação (lote 13–17) | Testes `Etapas13a17Tests` + Maestro | Teste no iPhone | Marcos testar no iPhone |
| 14 · Meta da mudança | Em validação (lote 13–17) | idem | idem | idem |
| 15 · Gastos a revisar | Em validação (lote 13–17) | idem | idem | idem |
| 16 · O que antecipa a mudança | Em validação (lote 13–17) | idem | idem | idem |
| 17 · Assistente local por texto | Em validação (lote 13–17) | idem | idem | idem |
| 18 · Privacidade comum e auditoria | Em validação (lote 18–22) | Testes `Etapas18a22Tests` + Maestro | Teste no iPhone | Marcos testar no iPhone |
| 19 · Relatório Markdown | Em validação (lote 18–22) | idem | Compartilhar e abrir nos agentes (manual) | idem |
| 20 · Gemini condicional | Em validação (lote 18–22) | Só transporte falso (Gemini remoto NÃO validado; bloqueado por política) | Teste sintético em Ajustes | idem |
| 21 · Voz com revisão | Em validação (lote 18–22) | Sem teste automático de microfone | Ditar em modo avião, negar permissão | idem |
| 22 · Validação de ponta a ponta | Em validação (lote 18–22) | `FluxoCompletoTests` + migração | Atualizar pelo App+ sem desinstalar | idem |

## Decisões

- Etapa 02: as telas e a lógica de família (pessoas, divisão, resumo por pessoa, store da família, intérprete de divisão, conversa ao vivo de divisão) saíram do projeto. A referência continua em `Soturnna/ContasFamilia @ 6f3686f`, para as Etapas 17, 20 e 21 reaproveitarem o que servir. Ficaram compilados: cofre, Keychain, Face ID, leitores de OFX/CSV e prints, Vision, cliente Gemini, fala e vozes, todos sem uso até a etapa certa.
- Etapa 02: exemplos e galeria de estados só em builds de depuração. O app instalado mostra estados vazios.

- Etapa 07 (ajuste): seletor de arquivo em modo cópia; o fileImporter não respondia ao toque no OFX.
- Etapas 03–07: Marcos pediu para fazer cinco etapas de uma vez, com uma validação só no iPhone ao final.
- Auditoria de 17/12 (GPT, validada pelo Claude): projeção de 30 dias com faturas e parcelas; estorno único de pagamento de dívida; parcela calculada vale no pagamento; "Atualizar saldo" não devolve parcelas pagas; cartão arquivado não muda histórico; FITID na importação; sinais ambíguos não invertem sozinhos; linhas rejeitadas visíveis; capa e bloqueio numa janela por cima das folhas; cópia de segurança cifrada; só o último commit da main vira Release.
- Dois agentes no repositório: só o Claude faz commit na `main`; o GPT audita e propõe por branch/PR.
- Etapas 13–17 num lote (pedido do Marcos em 17/12). Esquema do cofre continua na versão 1: os campos novos (meta, movimentos, decisões e limites dos achados) são opcionais e um cofre antigo abre igual.
- Etapas 18–22 num lote (pedido do Marcos em 18/12). Gemini externo bloqueado por política de build (`PoliticaGemini.redeLiberada = false`); voz só no aparelho, sem gravação.
