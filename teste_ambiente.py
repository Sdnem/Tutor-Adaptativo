"""Fase 0 - verifica se o ambiente do tutor está pronto.

Checa três coisas, nesta ordem:
  1. ANTHROPIC_API_KEY NÃO está definida (o uso tem que sair da cota do Pro).
  2. Os usuários TUTOR e SANDBOX conseguem conectar no Oracle.
  3. O Agent SDK responde usando o login do Claude Code.

Uso (com o venv ativado, na pasta do projeto):
    python teste_ambiente.py
"""
import asyncio
import os
import sys

import oracledb
from dotenv import load_dotenv
from claude_agent_sdk import (
    AssistantMessage,
    ClaudeAgentOptions,
    ResultMessage,
    SystemMessage,
    TextBlock,
    query,
)

load_dotenv()  # lê o .env da pasta atual


def checar_chave_api() -> bool:
    if os.environ.get("ANTHROPIC_API_KEY"):
        print("[ERRO] ANTHROPIC_API_KEY está definida. Remova-a antes de continuar.")
        return False
    print("[OK]   ANTHROPIC_API_KEY não está definida.")
    return True


def checar_oracle() -> bool:
    dsn = os.environ["ORACLE_DSN"]
    tudo_ok = True
    for prefixo in ("TUTOR", "SANDBOX"):
        usuario = os.environ[f"{prefixo}_USER"]
        try:
            with oracledb.connect(
                user=usuario,
                password=os.environ[f"{prefixo}_PASSWORD"],
                dsn=dsn,
            ) as conn:
                versao = conn.version  # ler ANTES de sair do "with", que fecha a conexão
                with conn.cursor() as cur:
                    cur.execute("select user from dual")
                    (conectado_como,) = cur.fetchone()
            print(f"[OK]   Oracle {versao}: conectado como {conectado_como}.")
        except oracledb.Error as erro:
            print(f"[ERRO] Oracle ({usuario}): {erro}")
            tudo_ok = False
    return tudo_ok


async def checar_claude() -> bool:
    opcoes = ClaudeAgentOptions(
        tools=[],              # nenhuma ferramenta nativa (Bash, Read, Edit...)
        setting_sources=[],    # ignora as configurações do seu ~/.claude
        max_turns=1,           # uma resposta e pronto
    )
    ok = False
    async for msg in query(prompt="Responda só com a palavra: OK", options=opcoes):
        if isinstance(msg, SystemMessage) and msg.subtype == "init":
            origem = msg.data.get("apiKeySource")
            print(f"[INFO] Origem da autenticação: {origem}")
            if origem == "ANTHROPIC_API_KEY":
                print("[ERRO] O SDK está usando chave de API, não o login do Pro.")
                return False
        elif isinstance(msg, AssistantMessage):
            for bloco in msg.content:
                if isinstance(bloco, TextBlock):
                    print(f"[INFO] Resposta do modelo: {bloco.text.strip()}")
        elif isinstance(msg, ResultMessage):
            ok = not msg.is_error
            status = "OK" if ok else "ERRO"
            print(f"[{status}]   Claude respondeu em {msg.duration_ms} ms.")
    return ok


def main() -> int:
    if not checar_chave_api():
        return 1
    resultados = [checar_oracle(), asyncio.run(checar_claude())]
    if all(resultados):
        print("\nAmbiente da Fase 0 pronto.")
        return 0
    print("\nAlgo falhou. Veja as linhas [ERRO] acima.")
    return 1


if __name__ == "__main__":
    sys.exit(main())