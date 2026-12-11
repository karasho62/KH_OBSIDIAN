-- =============================================================================
-- AI-Lab PostgreSQL 16 + pgvector Initialization (D:\ai-lab\stack\init-db.sql)
-- Executed automatically by psql on first container initialization.
-- Creates:
--   1. `litellm` : Virtual API keys, per-PC/friend token tracking & model store
--   2. `rag_dev` : LocalHK AI Engineer / LLMOps portfolio vector DB (`vector`)
-- =============================================================================

SELECT 'CREATE DATABASE litellm'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'litellm')\gexec

SELECT 'CREATE DATABASE rag_dev'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'rag_dev')\gexec

\connect rag_dev

CREATE EXTENSION IF NOT EXISTS vector;
