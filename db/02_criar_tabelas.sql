-- Fase 1 - modelo de dados do schema TUTOR.
-- Rodar conectado como TUTOR (nao como SYS):
--   docker cp 02_criar_tabelas.sql oracle-tutor:/tmp/
--   docker exec -it oracle-tutor sqlplus tutor/SUA_SENHA@FREEPDB1
--   SQL> @/tmp/02_criar_tabelas.sql
--
-- Regra usada no modelo: guardar FATOS (cada tentativa, cada chamada ao
-- modelo) e DERIVAR contagens com consultas. Contadores gravados em coluna
-- (acertos recentes, vezes usado) saem de sincronia no primeiro bug.

SET SQLBLANKLINES ON
-- Para no primeiro erro: evita uma cascata de erros dificil de ler.
WHENEVER SQLERROR EXIT SQL.SQLCODE

------------------------------------------------------------------------
-- TEMA: assuntos praticados. O pre-requisito aponta para outro tema.
------------------------------------------------------------------------
CREATE TABLE tema (
  id_tema         NUMBER GENERATED ALWAYS AS IDENTITY,
  nome            VARCHAR2(100)  NOT NULL,
  descricao       VARCHAR2(1000),
  id_tema_prereq  NUMBER,
  dt_criacao      DATE DEFAULT SYSDATE NOT NULL,
  CONSTRAINT tema_pk        PRIMARY KEY (id_tema),
  CONSTRAINT tema_nome_uk   UNIQUE (nome),
  CONSTRAINT tema_prereq_fk FOREIGN KEY (id_tema_prereq) REFERENCES tema (id_tema),
  CONSTRAINT tema_prereq_ck CHECK (id_tema_prereq <> id_tema)
);

------------------------------------------------------------------------
-- PERFIL_TEMA: uma linha por tema (o tutor tem um usuario so: voce).
-- Guarda apenas o que NAO da para derivar: o nivel atual, que e uma
-- decisao tomada por regras.py. Acertos recentes e ultima pratica
-- vem da view V_DESEMPENHO_RECENTE, calculados a partir de TENTATIVA.
------------------------------------------------------------------------
CREATE TABLE perfil_tema (
  id_tema             NUMBER NOT NULL,
  nivel               NUMBER(1) DEFAULT 1 NOT NULL,
  dt_alteracao_nivel  TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT perfil_tema_pk       PRIMARY KEY (id_tema),
  CONSTRAINT perfil_tema_fk       FOREIGN KEY (id_tema) REFERENCES tema (id_tema),
  CONSTRAINT perfil_tema_nivel_ck CHECK (nivel BETWEEN 1 AND 5)
);

------------------------------------------------------------------------
-- EXERCICIO: o banco de exercicios gerado em lote na Fase 2.
-- TESTES usa o tipo JSON nativo: a geracao com output_format ja devolve
-- JSON, e o banco recusa texto que nao seja JSON valido.
-- Rejeitados tambem sao gravados, com o motivo: ajuda a melhorar o prompt.
------------------------------------------------------------------------
CREATE TABLE exercicio (
  id_exercicio       NUMBER GENERATED ALWAYS AS IDENTITY,
  id_tema            NUMBER        NOT NULL,
  nivel              NUMBER(1)     NOT NULL,
  enunciado          CLOB          NOT NULL,
  script_preparacao  CLOB,
  solucao            CLOB          NOT NULL,
  testes             JSON          NOT NULL,
  status             VARCHAR2(10)  NOT NULL,
  motivo_rejeicao    VARCHAR2(4000),
  dt_criacao         TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT exercicio_pk        PRIMARY KEY (id_exercicio),
  CONSTRAINT exercicio_tema_fk   FOREIGN KEY (id_tema) REFERENCES tema (id_tema),
  CONSTRAINT exercicio_nivel_ck  CHECK (nivel BETWEEN 1 AND 5),
  CONSTRAINT exercicio_status_ck CHECK (status IN ('VALIDADO', 'REJEITADO')),
  CONSTRAINT exercicio_motivo_ck CHECK (status = 'VALIDADO' OR motivo_rejeicao IS NOT NULL)
);

------------------------------------------------------------------------
-- TENTATIVA: cada resposta sua. RESULTADO distingue o tipo de erro,
-- o que o agente da Fase 4 usa para responder "por que errei?".
------------------------------------------------------------------------
CREATE TABLE tentativa (
  id_tentativa    NUMBER GENERATED ALWAYS AS IDENTITY,
  id_exercicio    NUMBER        NOT NULL,
  codigo_enviado  CLOB          NOT NULL,
  resultado       VARCHAR2(20)  NOT NULL,
  detalhe         CLOB,
  dt_tentativa    TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT tentativa_pk           PRIMARY KEY (id_tentativa),
  CONSTRAINT tentativa_exercicio_fk FOREIGN KEY (id_exercicio) REFERENCES exercicio (id_exercicio),
  CONSTRAINT tentativa_resultado_ck CHECK (resultado IN ('ACERTO', 'FALHA_TESTE', 'ERRO_COMPILACAO', 'TIMEOUT'))
);

------------------------------------------------------------------------
-- LOG_LLM: cada chamada ao modelo, para medir quanto da cota do Pro
-- o tutor consome. Tokens ficam opcionais (nem toda chamada informa).
-- BOOLEAN em tabela e suportado a partir do Oracle 23ai.
------------------------------------------------------------------------
CREATE TABLE log_llm (
  id_log          NUMBER GENERATED ALWAYS AS IDENTITY,
  dt_chamada      TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  operacao        VARCHAR2(30)  NOT NULL,
  duracao_ms      NUMBER,
  sucesso         BOOLEAN       NOT NULL,
  tokens_entrada  NUMBER,
  tokens_saida    NUMBER,
  mensagem_erro   VARCHAR2(4000),
  CONSTRAINT log_llm_pk          PRIMARY KEY (id_log),
  CONSTRAINT log_llm_operacao_ck CHECK (operacao IN ('GERAR_EXERCICIO', 'CONVERSAR'))
);

------------------------------------------------------------------------
-- Indices. O Oracle NAO cria indice em chave estrangeira sozinho.
-- Sem eles, joins ficam lentos e um DELETE no pai trava a tabela filha.
-- (TEMA.id_tema_prereq fica sem indice: a tabela tera poucas linhas.)
------------------------------------------------------------------------
-- Atende a busca da Fase 3: "exercicio VALIDADO deste tema neste nivel".
CREATE INDEX exercicio_tema_nivel_ix ON exercicio (id_tema, nivel, status);

-- Atende o join com EXERCICIO e as "ultimas 5 tentativas".
CREATE INDEX tentativa_exercicio_ix ON tentativa (id_exercicio, dt_tentativa);

------------------------------------------------------------------------
-- V_DESEMPENHO_RECENTE: o que regras.py le para decidir o nivel.
-- Pega as 5 tentativas mais recentes de cada tema e conta os acertos.
------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_desempenho_recente AS
WITH ultimas AS (
  SELECT e.id_tema,
         t.resultado,
         t.dt_tentativa,
         ROW_NUMBER() OVER (PARTITION BY e.id_tema
                            ORDER BY t.dt_tentativa DESC, t.id_tentativa DESC) AS rn
    FROM tentativa t
    JOIN exercicio e ON e.id_exercicio = t.id_exercicio
)
SELECT te.id_tema,
       te.nome,
       p.nivel,
       COUNT(u.rn)                                         AS tentativas_recentes,
       COUNT(CASE WHEN u.resultado = 'ACERTO' THEN 1 END) AS acertos_recentes,
       MAX(u.dt_tentativa)                                 AS dt_ultima_pratica
  FROM tema te
  JOIN perfil_tema p   ON p.id_tema = te.id_tema
  LEFT JOIN ultimas u  ON u.id_tema = te.id_tema AND u.rn <= 5
 GROUP BY te.id_tema, te.nome, p.nivel;

------------------------------------------------------------------------
-- Carga inicial: 4 temas, como o plano sugere ("comece pequeno").
------------------------------------------------------------------------
INSERT INTO tema (nome, descricao)
VALUES ('Cursores', 'Cursores explicitos e implicitos, FOR loop de cursor, atributos FOUND/NOTFOUND/ROWCOUNT.');

INSERT INTO tema (nome, descricao)
VALUES ('Excecoes', 'Excecoes predefinidas e do usuario, RAISE_APPLICATION_ERROR, propagacao e WHEN OTHERS.');

INSERT INTO tema (nome, descricao, id_tema_prereq)
VALUES ('BULK COLLECT e FORALL', 'Processamento em lote com colecoes, LIMIT e SAVE EXCEPTIONS.',
        (SELECT id_tema FROM tema WHERE nome = 'Cursores'));

INSERT INTO tema (nome, descricao)
VALUES ('Triggers', 'Triggers de linha e de comando, OLD/NEW, ordem de disparo e tabela mutante.');

-- Todo tema comeca no nivel 1.
INSERT INTO perfil_tema (id_tema)
SELECT id_tema FROM tema;

COMMIT;

------------------------------------------------------------------------
-- Conferencia
------------------------------------------------------------------------
SELECT table_name FROM user_tables ORDER BY table_name;

SELECT * FROM v_desempenho_recente ORDER BY id_tema;

WHENEVER SQLERROR CONTINUE

------------------------------------------------------------------------
-- Para recomecar do zero durante o desenvolvimento (APAGA OS DADOS).
-- Descomente e rode so quando quiser recriar tudo.
------------------------------------------------------------------------
-- DROP VIEW  v_desempenho_recente;
-- DROP TABLE tentativa   PURGE;
-- DROP TABLE log_llm     PURGE;
-- DROP TABLE exercicio   PURGE;
-- DROP TABLE perfil_tema PURGE;
-- DROP TABLE tema        PURGE;
