# Tutor adaptativo de PL/SQL

Projeto pessoal do Pedro: um tutor de PL/SQL que roda localmente, usa o plano Pro
via Claude Agent SDK e se adapta ao nível do aluno. O plano completo, com o porquê
de cada fase, está em `docs/PLANO.md`. Leia esse arquivo antes de começar uma fase.

## Como trabalhar comigo

- Estou desenvolvendo experiência prática e quero aprender com o projeto, não só
  recebê-lo pronto. Ao propor código, explique o porquê das escolhas e as
  alternativas descartadas.
- Trabalhe em passos pequenos, um arquivo ou função por vez, e diga como testar
  cada passo antes de seguir.
- Foco em boas práticas e em prevenir problemas futuros. Aponte riscos que você
  perceber, mesmo que eu não tenha perguntado.
- Antes de começar uma fase nova, apresente um plano e espere minha aprovação.
- Respostas em português (pt-BR).

## Status

- Fase 0 (ambiente): concluída. Oracle 26ai Free no Docker (container
  `oracle-tutor`, PDB `FREEPDB1`), venv com claude-agent-sdk, python-oracledb e
  streamlit, usuários TUTOR e SANDBOX criados (`db/01_criar_usuarios.sql`).
- Fase 1 (modelo de dados): `db/02_criar_tabelas.sql`. Marque como concluída
  quando o script tiver rodado e as constraints tiverem sido testadas.
- Próxima: Fase 2 (camada de LLM e banco de exercícios).

## Decisões já tomadas (diferem do plano original)

- Guardar fatos e derivar contagens. `PERFIL_TEMA` guarda só o `nivel`. Acertos
  recentes e data da última prática vêm da view `V_DESEMPENHO_RECENTE`, calculada
  sobre `TENTATIVA`. `EXERCICIO` não tem `VEZES_USADO`: conte em `TENTATIVA`.
- `TENTATIVA.RESULTADO` pode ser `ACERTO`, `FALHA_TESTE`, `ERRO_COMPILACAO` ou
  `TIMEOUT`.
- `EXERCICIO.TESTES` usa o tipo JSON nativo. Exercícios rejeitados também são
  gravados, com `MOTIVO_REJEICAO`.

## Princípios da arquitetura (não violar)

- Regras e correção sem IA. A regra de dificuldade fica em `tutor/regras.py`, e a
  correção executa testes no banco. O modelo nunca decide a nota.
- Só a pasta `tutor/llm/` conhece o provedor de IA. Os demais módulos dependem da
  interface `ProvedorLLM`.
- Prompts ficam em `prompts/`, um arquivo `.md` por prompt.
- Código de exercício roda só no schema SANDBOX, com `call_timeout` e limpeza
  após cada tentativa. Nunca no schema TUTOR.
- As ferramentas do agente do tutor são só de leitura. Quem grava o progresso é
  o código Python após a correção.

## Segurança

- Nunca defina nem sugira a variável `ANTHROPIC_API_KEY`. O uso deve sair da
  cota do plano Pro, não de créditos de API.
- Senhas ficam só no `.env`, que está no `.gitignore`. Nunca coloque senha em
  código, em script SQL versionado ou em mensagem de commit.
- No agente do tutor (Fase 4), mantenha `setting_sources=[]` e as ferramentas
  nativas do SDK em `disallowed_tools`. Isso também impede que este CLAUDE.md
  seja carregado pelo tutor.

## Comandos úteis

```bash
source .venv/bin/activate
docker exec -it oracle-tutor sqlplus tutor/SENHA@FREEPDB1
docker cp db/ARQUIVO.sql oracle-tutor:/tmp/   # depois: @/tmp/ARQUIVO.sql
```
