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

## Decisões

- Etapa 02: as telas e a lógica de família (pessoas, divisão, resumo por pessoa, store da família, intérprete de divisão, conversa ao vivo de divisão) saíram do projeto. A referência continua em `Soturnna/ContasFamilia @ 6f3686f`, para as Etapas 17, 20 e 21 reaproveitarem o que servir. Ficaram compilados: cofre, Keychain, Face ID, leitores de OFX/CSV e prints, Vision, cliente Gemini, fala e vozes, todos sem uso até a etapa certa.
- Etapa 02: exemplos e galeria de estados só em builds de depuração. O app instalado mostra estados vazios.
| 08 · Fatura por prints | Em andamento (lote 08–12) | Código local | Build e validação | Validar com o lote |
| 09 · Orçamento e painel | Em andamento (lote 08–12) | Código local | idem | idem |
| 10 · Devo e os três contratos | Em andamento (lote 08–12) | Código local | idem | idem |
| 11 · Registrar parcelas e consignado | Em andamento (lote 08–12) | Código local | idem | idem |
| 12 · Dívida por imagem | Em andamento (lote 08–12) | Código local | idem | idem |

- Etapa 07 (ajuste): seletor de arquivo em modo cópia; o fileImporter não respondia ao toque no OFX.
- Etapas 03–07: Marcos pediu para fazer cinco etapas de uma vez, com uma validação só no iPhone ao final.
