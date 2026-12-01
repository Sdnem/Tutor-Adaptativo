-- Fase 0 - cria os usuários TUTOR e SANDBOX no PDB FREEPDB1.
-- Rodar como SYS:  docker exec -it oracle-tutor sqlplus / as sysdba
-- e depois:        @/caminho/01_criar_usuarios.sql   (ou colar o conteúdo)

ALTER SESSION SET CONTAINER = FREEPDB1;

-- Troque as senhas antes de rodar (e use as mesmas no .env).
DEFINE senha_tutor   = 'SenhaTutor'
DEFINE senha_sandbox = 'SenhaSandbox'

-- TUTOR: guarda temas, perfil, exercícios, tentativas e log.
CREATE USER tutor IDENTIFIED BY "&senha_tutor"
  DEFAULT TABLESPACE users
  QUOTA 500M ON users;

GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE,
      CREATE VIEW, CREATE PROCEDURE, CREATE TRIGGER
   TO tutor;

-- SANDBOX: só executa o código dos exercícios.
-- Cota pequena: um loop de INSERT não enche o disco.
CREATE USER sandbox IDENTIFIED BY "&senha_sandbox"
  DEFAULT TABLESPACE users
  QUOTA 50M ON users;

-- CREATE TRIGGER e CREATE SEQUENCE entram porque "triggers" é um dos
-- primeiros temas do plano; sem eles, esses exercícios falhariam no SANDBOX.
GRANT CREATE SESSION, CREATE TABLE, CREATE PROCEDURE,
      CREATE TRIGGER, CREATE SEQUENCE
   TO sandbox;

-- Conferência
SELECT username, default_tablespace, account_status
  FROM dba_users
 WHERE username IN ('TUTOR', 'SANDBOX');

SELECT grantee, privilege
  FROM dba_sys_privs
 WHERE grantee IN ('TUTOR', 'SANDBOX')
 ORDER BY grantee, privilege;
