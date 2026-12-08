# Plano: Tutor Adaptativo de PL/SQL com Claude Agent SDK

Criado em 18/11/2026. Status atual e decisões tomadas depois do plano: ver `CLAUDE.md`.

## Visão geral

Um tutor de PL/SQL que roda no computador pessoal, usa o plano Pro via Claude Agent SDK e se adapta ao nível do aluno: explica onde ele erra e sobe a dificuldade onde ele já domina. Prazo estimado: 6 a 8 fins de semana.

**Três princípios guiam o projeto:**

- **Regras e correção sem IA.** A regra de dificuldade fica em código, e a correção executa testes no banco. O modelo escreve exercícios e explicações; não decide a nota.
- **Banco de exercícios no centro.** Exercícios são gerados em lote, validados e reaproveitados. Isso economiza a cota do Pro, que é compartilhada com o uso normal do Claude.
- **Provedor trocável.** Só a pasta `llm/` conhece o SDK. Preço, limites e regras de uso mudam; trocar de provedor deve ser uma linha de configuração.

**O que muda com o SDK.** O Agent SDK é o Claude Code rodando como biblioteca e já traz ferramentas nativas (ler e editar arquivos, executar comandos no terminal). Para um tutor, isso é risco sem benefício. Desligar essas ferramentas faz parte do projeto (Fase 4).

**Uso do plano Pro.** Logado com o plano, o Agent SDK consome os limites da assinatura, não créditos de API. Vale só para uso pessoal: produtos para outras pessoas exigem chave de API.

## Estrutura do projeto

```
tutor/
├── .env                  # senhas do Oracle (listado no .gitignore)
├── config.toml           # provedor = "claude_sdk", regras de nível etc.
├── prompts/              # um arquivo .md por prompt
├── db/                   # DDL do TUTOR, script de limpeza do SANDBOX
├── tutor/
│   ├── llm/
│   │   ├── base.py       # interface ProvedorLLM
│   │   └── claude_sdk.py # ProvedorClaudeSDK
│   ├── repositorio.py    # acesso ao schema TUTOR
│   ├── sandbox.py        # executa a solução e roda os testes
│   ├── regras.py         # regra de dificuldade (sem IA)
│   └── ferramentas.py    # funções Python que o agente pode chamar
├── gerar_banco.py        # script que gera exercícios em lote
└── app.py                # interface Streamlit
```

**Por quê:** `regras.py`, `sandbox.py` e `ferramentas.py` não sabem qual modelo está sendo usado. Para trocar de provedor, mexe-se em um único arquivo. Prompts em arquivos separados ficam fáceis de ajustar e versionar.

**No banco, dois schemas separados:**

- **TUTOR:** temas, perfil, exercícios, tentativas, log.
- **SANDBOX:** executa o código dos exercícios. Privilégios mínimos, cota de espaço limitada, limpo após cada tentativa. Assim um DROP ou um loop infinito no código testado não põe o histórico em risco.

## Fase 0: Ambiente — CONCLUÍDA

- Docker com Oracle AI Database 26ai Free (imagem Full).
- Claude Code instalado e logado com a conta Pro (o SDK reaproveita esse login).
- Ambiente virtual com `claude-agent-sdk`, `python-oracledb` e `streamlit`.
- Repositório Git com `.gitignore` incluindo `.env` e `.venv/`.
- Usuários TUTOR e SANDBOX criados (`db/01_criar_usuarios.sql`).

**Cuidado:** não defina a variável de ambiente `ANTHROPIC_API_KEY`. Se ela existir, o Claude Code usa a chave em vez do login, e o uso vira cobrança de API (ou falha, se a chave não tiver crédito).

## Fase 1: Modelo de dados — script em `db/02_criar_tabelas.sql`

Cinco tabelas no schema TUTOR guardam tudo que o modelo de linguagem não consegue lembrar de forma confiável.

| Tabela | Guarda |
| --- | --- |
| TEMA | Os assuntos praticados (nome, descrição, pré-requisito) |
| PERFIL_TEMA | O nível atual em cada tema |
| EXERCICIO | O banco de exercícios: enunciado, script de preparação, solução, testes (JSON), nível, status (VALIDADO/REJEITADO) |
| TENTATIVA | Cada resposta: exercício, código enviado, resultado, detalhe, data |
| LOG_LLM | Cada chamada ao modelo: data, operação, duração, sucesso, tokens |

A view `V_DESEMPENHO_RECENTE` calcula acertos nas últimas 5 tentativas e a data da última prática por tema.

**Por quê o perfil fica no banco:** o modelo não lembra nada entre sessões, e a "impressão" dele sobre o nível do aluno não é confiável.

**Por quê LOG_LLM:** a cota do Pro é compartilhada com o uso normal do Claude. O log mostra quanto o tutor consome e onde vale economizar.

**Comece pequeno:** 4 temas cadastrados (Cursores, Exceções, BULK COLLECT e FORALL, Triggers).

## Fase 2: Camada de LLM e banco de exercícios (1 a 2 fins de semana)

Ao fim desta fase, um script gera exercícios em lote e só marca como VALIDADO os que passam nos próprios testes.

**2.1 Interface.** O resto do sistema depende só dela:

```python
class ProvedorLLM(ABC):
    @abstractmethod
    async def gerar_estruturado(self, prompt: str, schema: dict) -> dict: ...

    @abstractmethod
    async def conversar(self, mensagem: str, sessao_id: str | None,
                        ferramentas: list) -> RespostaChat: ...
```

**2.2 Gerar com `query()`.** Cada geração é independente, e `query()` abre uma sessão nova a cada chamada. Pedir saída estruturada com `output_format` (um JSON Schema) contendo enunciado, script de preparação, solução e testes. Sem formato garantido, o modelo às vezes devolve texto que o código não consegue interpretar.

**2.3 Correção por execução (`sandbox.py`).** Cada exercício tem três partes:

- Script de preparação: cria tabelas e insere dados.
- O código a testar: por exemplo, uma procedure que calcula comissão.
- Testes: consultas que chamam o código e comparam com o resultado esperado.

Na conexão Python, definir `call_timeout` para derrubar loops infinitos. Ao final, um script remove todos os objetos do SANDBOX.

**2.4 `gerar_banco.py`.** Para cada tema e nível, gera N exercícios, executa a solução no SANDBOX e grava como VALIDADO só os que passam (os demais como REJEITADO, com o motivo). Rodar de vez em quando; no dia a dia, o tutor tira exercícios do banco. É o ponto que mais economiza cota.

## Fase 3: Ciclo de prática no terminal (1 fim de semana)

Ao fim desta fase, o tutor já é utilizável no terminal, e o modelo só é chamado quando falta exercício no banco.

- `regras.py` escolhe tema e nível: mais de 80% de acertos nos últimos 5 exercícios sobe o nível; menos de 50% desce e pede explicação.
- O tutor pega no banco um exercício VALIDADO que o aluno ainda não fez.
- O aluno responde, e `sandbox.py` corrige executando os testes.
- O nível é atualizado em PERFIL_TEMA e a tentativa é gravada em TENTATIVA.

**Por quê ainda sem agente:** valida-se toda a lógica sem gastar cota e sem misturar problemas de IA com problemas de regra. Se a dificuldade estiver errada, o defeito só pode estar em `regras.py`.

## Fase 4: Virar agente (1 fim de semana)

Ao fim desta fase, o aluno conversa com o tutor ("por que errei?", "me explica com outro exemplo"), e ele consulta os dados com ferramentas só de leitura.

Usar o `ClaudeSDKClient`, que mantém a mesma sessão em várias trocas e é o indicado para chat. As funções de `ferramentas.py` viram ferramentas do agente com `@tool` e `create_sdk_mcp_server`, referenciadas como `mcp__<servidor>__<ferramenta>`.

```python
opcoes = ClaudeAgentOptions(
    system_prompt=carregar_prompt("sistema_tutor.md"),
    mcp_servers={"tutor": servidor_tutor},
    allowed_tools=["mcp__tutor__consultar_perfil",
                   "mcp__tutor__ver_tentativa",
                   "mcp__tutor__buscar_exercicio"],
    disallowed_tools=["Bash", "Read", "Write", "Edit",
                      "Glob", "Grep", "WebFetch", "WebSearch"],
    setting_sources=[],   # não carrega configurações do ~/.claude nem o CLAUDE.md
    max_turns=6,          # impede loops longos que gastam cota
)
```

**Por quê cada linha:**

- **`disallowed_tools`:** `allowed_tools` só aprova ferramentas automaticamente; não restringe o agente a elas. Quem tira uma ferramenta do contexto é `disallowed_tools`. Conferir a lista de ferramentas nativas na documentação da versão instalada.
- **`setting_sources=[]`:** desliga configurações lidas do disco, para que o Claude Code pessoal não interfira no tutor.
- **`max_turns`:** limita quantos passos o agente dá por pergunta, protegendo a cota.
- **Ferramentas só de leitura:** o agente consulta perfil e tentativas, mas quem grava o progresso é o código após a correção. O modelo nunca altera a nota.

## Fase 5: Interface Streamlit (1 fim de semana)

Ao fim desta fase, o tutor tem três telas no navegador.

- **Exercício:** enunciado, editor de código e botão "Enviar".
- **Conversa:** chat com o tutor sobre o exercício atual.
- **Progresso:** nível por tema e histórico de tentativas.

**Ponto técnico a prevenir:** o Streamlit reexecuta o script inteiro a cada clique, e o SDK é assíncrono. Guardar o `session_id` da conversa em `st.session_state` e retomar a sessão a cada mensagem, em vez de manter um cliente aberto entre reexecuções. Do jeito ingênuo, a conversa "esquece" o contexto a cada clique.

## Fase 6: Refinamentos

- **Revisão espaçada:** temas dominados voltam a aparecer com o tempo.
- **Questões conceituais:** múltipla escolha com gabarito fixo, para temas que não dá para testar executando código.
- **ProvedorOllama:** modelo local para explicações do dia a dia, sem gastar cota. Graças à interface da Fase 2, é só mais uma implementação.

## Cuidados ao longo do projeto

- Nunca definir `ANTHROPIC_API_KEY`: o uso deve sair da cota do Pro.
- Manter as ferramentas nativas do SDK desligadas e as ferramentas do agente só de leitura.
- Código de exercício roda só no SANDBOX, com `call_timeout` e limpeza após cada tentativa.
- Versionar no Git desde o primeiro dia.
- O uso via plano Pro vale para projeto pessoal. As regras já mudaram em 2026; a interface `ProvedorLLM` deixa a troca de provedor barata.

## Referências

- [Agent SDK: referência Python](https://code.claude.com/docs/en/agent-sdk/python)
- [Agent SDK: visão geral](https://code.claude.com/docs/en/agent-sdk/overview)
- [Usar o Claude Agent SDK com seu plano Claude](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan)
- [Oracle AI Database Free: downloads](https://www.oracle.com/database/free/download/)
- [Oracle Container Registry: imagem database/free](https://container-registry.oracle.com/ords/ocr/ba/database/free)
