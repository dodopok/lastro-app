# Lastro

Orçamento pessoal: um número por dia, até o próximo salário. O mês começa quando o salário cai, os gastos chegam sozinhos
e o app só pergunta o que não entendeu.

```
App/                  app para iPhone (SwiftUI, iOS 26 ou mais novo)
AppTests/             abre cada tela com dados de exemplo e fotografa
Packages/LastroKit/   as contas: meses, avisos do banco, importação, previsão. Sem interface.
web/                  versão web e servidor (Node 22, sem dependências)
project.yml           projeto do Xcode, gerado com XcodeGen
```

## Rodar

```sh
brew install xcodegen
xcodegen generate
open Lastro.xcodeproj
swift test --package-path Packages/LastroKit   # só as contas, em segundos
```

## Versão web e servidor

O servidor entrega as mesmas telas no navegador, guarda os dados e lê o Meu Pluggy a cada seis horas. O app do iPhone funciona
sozinho ou ligado a ele: em Ajustes, Versão web, entre com o endereço e a senha. Quando os dois lados mudam ao mesmo tempo, o
servidor junta as mudanças.

```sh
cd web
npm test
LASTRO_SECRET=$(openssl rand -hex 32) LASTRO_CODE=TESTE-1234 LASTRO_INSECURE=1 node server.js   # http://localhost:3000
```

| Variável | Para que serve |
| --- | --- |
| `LASTRO_SECRET` | Chave que criptografa os dados. Sem ela, nada do que está gravado abre. |
| `LASTRO_CODE` | Código de uso único para criar a senha. Trocar o código permite criar outra. |
| `DATA_DIR` | Pasta do banco. Precisa ser um disco que não some entre versões. |
| `PORT` | Porta, 3000 se faltar. |
| `LASTRO_INSECURE` | `1` só para testar sem HTTPS. |

`web/public/kit.js` repete as contas do `LastroKit`. `golden.json` guarda os resultados do Swift, e os testes conferem se os dois
batem. Mudou uma conta num lado, mude no outro.

## Pagar as contas

No dia do salário, `#/pagar` mostra as contas dele uma por uma. Com a chave Pix guardada na conta, `web/public/pix.js` monta o copia
e cola já com o valor do mês, no formato do Banco Central. O Lastro não move dinheiro: você cola no banco, confere o nome e confirma.
"Já paguei" desconta do saldo na hora, e o banco confirma depois sem repetir.

## Como os gastos entram

- **Na hora:** uma automação do Atalhos (iOS 27, gatilho Notificação) manda o aviso do banco para a ação "Anotar aviso do banco".
  Compras por aproximação usam o gatilho Carteira e a ação "Anotar compra da Carteira".
- **Todo dia:** o Meu Pluggy confirma os avisos e completa o que faltou, sem repetir.
- **À mão:** extrato em OFX ou CSV, gasto em dinheiro, e "Recebi" para o salário que caiu antes de o banco mostrar.

## Avisos

Conta vencendo, salário que caiu, dinheiro que não cobre o que vence, limite no fim e resumo de segunda. O app agenda no próprio iPhone.
Na web o servidor manda por Web Push (`web/push.js`), sem dependências. No iPhone, o site precisa estar na Tela de Início.

## TestFlight

Tudo que entra no `main` vira uma versão nova (`.github/workflows/testflight.yml`). Precisa destes segredos no repositório:
`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` e `APPLE_TEAM_ID`.

## Privacidade

Este repositório é público. Dados de verdade, arquivos de início e chaves nunca entram aqui: os exemplos são inventados.

Sem a versão web, tudo fica no iPhone. Com ela, os dados também ficam no servidor de quem instalou, criptografados e atrás de senha.
