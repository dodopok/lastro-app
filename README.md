# Lastro

Orçamento pessoal: um número por dia, até o próximo salário. O mês começa quando o salário cai, os gastos chegam sozinhos
e o app só pergunta o que não entendeu.

```
App/                  app para iPhone (SwiftUI, iOS 26 ou mais novo)
AppTests/             abre cada tela com dados de exemplo e fotografa
Packages/LastroKit/   os modelos, a leitura que vem do servidor e a fila de mudanças. Sem interface.
web/                  o servidor, as contas e a versão web (Node 22, sem dependências)
project.yml           projeto do Xcode, gerado com XcodeGen
```

## Rodar

```sh
brew install xcodegen
xcodegen generate
open Lastro.xcodeproj
swift test --package-path Packages/LastroKit   # roda no Mac e no Linux, em segundos
```

## Versão web e servidor

O servidor guarda os dados, faz as contas, lê o Meu Pluggy a cada seis horas e entrega as telas no navegador. O app do iPhone
entra nele com o endereço e a senha, e mostra as mesmas contas. Quando dois aparelhos mudam ao mesmo tempo, o servidor junta.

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

### Onde ficam as contas

As contas existem num lugar só, `web/public/kit.js` e os módulos ao lado dele. Corrigiu uma, ela vale na web e no app assim que o servidor é publicado.

- `web/view.js` monta a leitura do app: todos os números que as telas mostram, já prontos. Um app antigo continua lendo respostas
  novas, então ali só se acrescenta campo. Nunca tire, renomeie nem mude o tipo de um.
- `web/actions.js` tem o que o app pede: mudar um campo, responder uma pergunta, importar um arquivo, desfazer.
- No iPhone, `Engine` só procura os números na leitura. O app mostra a mudança na hora, manda, e troca pelas contas que voltam.
- Sem internet, o app mostra a última leitura e não grava mudanças. Os avisos do banco são exceção: ficam guardados no iPhone e
  vão quando a internet volta, com a hora em que chegaram.
- Até a build 7, o app usa `GET` e `PUT /api/dados`. Essas rotas continuam iguais.

`web/test/golden.json` guarda resultados conferidos, para nenhuma conta mudar sem querer. `App/Resources/exemplo.json` são os dados
de exemplo do app: depois de mudar uma conta, rode `node tools/exemplo.js` em `web/`.

## Pagar as contas

No dia do salário, `#/pagar` mostra as contas dele uma por uma. Com a chave Pix guardada na conta, `web/public/pix.js` monta o copia
e cola já com o valor do mês, no formato do Banco Central. O Lastro não move dinheiro: você cola no banco, confere o nome e confirma.
"Já paguei" desconta do saldo na hora, e o banco confirma depois sem repetir.
No iPhone é a mesma tela, em Hoje e em Contas: a lista e os códigos vêm prontos na leitura (`pay`), então copiar funciona sem internet.

Quando a fatura chega por e-mail, `#/faturas` monta um script do Google Apps Script para você colar na sua conta. Ele roda lá, de hora
em hora, lê só os remetentes escolhidos e manda ao Lastro só o código, o valor, o vencimento, o remetente e o número da conta. O servidor
nunca vê a senha nem os e-mails. A chave do script só serve para mandar faturas e recibos. Uma fatura só entra sozinha na conta se o Gmail
confirmou o remetente e se quem recebe é o mesmo de antes; fora disso, a tela pergunta.

## Hoje e assinaturas

`web/public/previsao.js` faz o que a tela Hoje mostra de cara: a curva do saldo até o próximo salário (contas e entradas com data, mais
o ritmo de gasto), o "e se eu gastar hoje", o ritmo do mês e os próximos sete dias.

`web/public/assinaturas.js` monta o calendário de `#/assinaturas` com três fontes: os recibos do e-mail, o que se repete no banco e nos
cartões, e o que foi anotado à mão. O mesmo script do Gmail pode ler os recibos da Apple, do Google Play e da Stripe. Ele só usa os que o
Gmail confirmou e manda o nome do serviço, o valor, as datas e o final do cartão (`web/recibos.js` confere). Valor em dólar vira real pela
cotação do Banco Central. Recibos e anotações ficam fora do documento, porque um app antigo apaga campos que não conhece.

O Meu Pluggy aceita um CPF por conta. Pra ler os cartões de quem divide as contas com você, `#/chaves-par` guarda um segundo par de
chaves, com a autorização dela. Desse par só entram os cartões, nunca a conta nem o saldo.

## Como os gastos entram

- **Na hora:** uma automação do Atalhos (iOS 27, gatilho Notificação) manda o aviso do banco para a ação "Anotar aviso do banco".
  Compras por aproximação usam o gatilho Carteira e a ação "Anotar compra da Carteira".
- **Todo dia:** o Meu Pluggy confirma os avisos e completa o que faltou, sem repetir.
- **À mão:** extrato em OFX ou CSV, gasto em dinheiro, e "Recebi" para o salário que caiu antes de o banco mostrar.

## Avisos

Conta vencendo, salário que caiu, dinheiro que não cobre o que vence, limite no fim e resumo de segunda. O servidor escreve e o app agenda no próprio iPhone.
Na web o servidor manda por Web Push (`web/push.js`), sem dependências. No iPhone, o site precisa estar na Tela de Início.

## TestFlight

Tudo que entra no `main` vira uma versão nova (`.github/workflows/testflight.yml`). Precisa destes segredos no repositório:
`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` e `APPLE_TEAM_ID`.

## Privacidade

Este repositório é público. Dados de verdade, arquivos de início e chaves nunca entram aqui: os exemplos são inventados.

Os dados ficam no servidor de quem instalou, criptografados e atrás de senha. O iPhone guarda uma cópia da última leitura.
