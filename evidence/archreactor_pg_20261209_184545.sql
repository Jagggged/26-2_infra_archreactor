--
-- PostgreSQL database dump
--

\restrict rhOxxkZmbyccxdKdXEOhUJOdyW0aBLszNeePFpnDC3xTJD7Ba9zs2Hzn3YXY2BZ

-- Dumped from database version 16.16
-- Dumped by pg_dump version 16.16

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

ALTER TABLE IF EXISTS ONLY public.sim_logs DROP CONSTRAINT IF EXISTS sim_logs_build_id_fkey;
ALTER TABLE IF EXISTS ONLY public.projects DROP CONSTRAINT IF EXISTS projects_user_id_fkey;
ALTER TABLE IF EXISTS ONLY public.hazard_stats DROP CONSTRAINT IF EXISTS hazard_stats_log_id_fkey;
ALTER TABLE IF EXISTS ONLY public.files DROP CONSTRAINT IF EXISTS files_project_id_fkey;
ALTER TABLE IF EXISTS ONLY public.builds DROP CONSTRAINT IF EXISTS builds_file_id_fkey;
ALTER TABLE IF EXISTS ONLY public.assistant_executions DROP CONSTRAINT IF EXISTS assistant_executions_user_id_fkey;
DROP INDEX IF EXISTS public.ix_users_email;
DROP INDEX IF EXISTS public.ix_sim_logs_build_id;
DROP INDEX IF EXISTS public.ix_projects_user_id;
DROP INDEX IF EXISTS public.ix_hazard_stats_log_id;
DROP INDEX IF EXISTS public.ix_files_project_id;
DROP INDEX IF EXISTS public.ix_builds_file_id;
DROP INDEX IF EXISTS public.ix_assistant_execution_owner_created;
DROP INDEX IF EXISTS public.ix_assistant_execution_expires;
ALTER TABLE IF EXISTS ONLY public.users DROP CONSTRAINT IF EXISTS users_pkey;
ALTER TABLE IF EXISTS ONLY public.files DROP CONSTRAINT IF EXISTS uq_files_project_title;
ALTER TABLE IF EXISTS ONLY public.sim_logs DROP CONSTRAINT IF EXISTS sim_logs_pkey;
ALTER TABLE IF EXISTS ONLY public.projects DROP CONSTRAINT IF EXISTS projects_pkey;
ALTER TABLE IF EXISTS ONLY public.hazard_stats DROP CONSTRAINT IF EXISTS hazard_stats_pkey;
ALTER TABLE IF EXISTS ONLY public.files DROP CONSTRAINT IF EXISTS files_pkey;
ALTER TABLE IF EXISTS ONLY public.builds DROP CONSTRAINT IF EXISTS builds_pkey;
ALTER TABLE IF EXISTS ONLY public.assistant_usage DROP CONSTRAINT IF EXISTS assistant_usage_pkey;
ALTER TABLE IF EXISTS ONLY public.assistant_executions DROP CONSTRAINT IF EXISTS assistant_executions_pkey;
ALTER TABLE IF EXISTS ONLY public.alembic_version DROP CONSTRAINT IF EXISTS alembic_version_pkc;
DROP TABLE IF EXISTS public.users;
DROP TABLE IF EXISTS public.sim_logs;
DROP TABLE IF EXISTS public.projects;
DROP TABLE IF EXISTS public.hazard_stats;
DROP TABLE IF EXISTS public.files;
DROP TABLE IF EXISTS public.builds;
DROP TABLE IF EXISTS public.assistant_usage;
DROP TABLE IF EXISTS public.assistant_executions;
DROP TABLE IF EXISTS public.alembic_version;
SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: alembic_version; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.alembic_version (
    version_num character varying(32) NOT NULL
);


ALTER TABLE public.alembic_version OWNER TO archreactor;

--
-- Name: assistant_executions; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.assistant_executions (
    execution_id character varying(36) NOT NULL,
    user_id character varying(50) NOT NULL,
    artifact_sha256 character varying(64) NOT NULL,
    result_version character varying(64) NOT NULL,
    mode character varying(16) NOT NULL,
    created_at timestamp with time zone NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    payload json NOT NULL
);


ALTER TABLE public.assistant_executions OWNER TO archreactor;

--
-- Name: assistant_usage; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.assistant_usage (
    user_id character varying(50) NOT NULL,
    usage_date date NOT NULL,
    request_count integer NOT NULL,
    last_requested_at timestamp with time zone NOT NULL
);


ALTER TABLE public.assistant_usage OWNER TO archreactor;

--
-- Name: builds; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.builds (
    build_id uuid NOT NULL,
    file_id uuid NOT NULL,
    status character varying(16),
    binary_key character varying(512),
    assembly_key character varying(512),
    log text,
    stdout text,
    stderr text
);


ALTER TABLE public.builds OWNER TO archreactor;

--
-- Name: files; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.files (
    file_id uuid NOT NULL,
    project_id uuid NOT NULL,
    content text NOT NULL,
    lang character varying(16) NOT NULL,
    title character varying(255) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.files OWNER TO archreactor;

--
-- Name: hazard_stats; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.hazard_stats (
    stat_id uuid NOT NULL,
    log_id uuid NOT NULL,
    hazard_type character varying(32),
    count integer
);


ALTER TABLE public.hazard_stats OWNER TO archreactor;

--
-- Name: projects; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.projects (
    project_id uuid NOT NULL,
    user_id character varying(50) NOT NULL,
    title character varying(255) NOT NULL,
    last_modified timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.projects OWNER TO archreactor;

--
-- Name: sim_logs; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.sim_logs (
    log_id uuid NOT NULL,
    build_id uuid NOT NULL,
    total_cycles integer,
    cpi_value double precision
);


ALTER TABLE public.sim_logs OWNER TO archreactor;

--
-- Name: users; Type: TABLE; Schema: public; Owner: archreactor
--

CREATE TABLE public.users (
    user_id character varying(50) NOT NULL,
    email character varying(255) NOT NULL,
    password_hash character varying(255) NOT NULL,
    name character varying(100) NOT NULL,
    role character varying(20) DEFAULT 'student'::character varying NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.users OWNER TO archreactor;

--
-- Data for Name: alembic_version; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.alembic_version (version_num) FROM stdin;
f281a64b209e
\.


--
-- Data for Name: assistant_executions; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.assistant_executions (execution_id, user_id, artifact_sha256, result_version, mode, created_at, expires_at, payload) FROM stdin;
\.


--
-- Data for Name: assistant_usage; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.assistant_usage (user_id, usage_date, request_count, last_requested_at) FROM stdin;
\.


--
-- Data for Name: builds; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.builds (build_id, file_id, status, binary_key, assembly_key, log, stdout, stderr) FROM stdin;
\.


--
-- Data for Name: files; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.files (file_id, project_id, content, lang, title, created_at, updated_at) FROM stdin;
\.


--
-- Data for Name: hazard_stats; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.hazard_stats (stat_id, log_id, hazard_type, count) FROM stdin;
\.


--
-- Data for Name: projects; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.projects (project_id, user_id, title, last_modified) FROM stdin;
52b2d50c-68fb-4ac2-8e8a-910e9391ac0c	e2e_1796807002	Default Project	2026-12-09 09:03:25.427677+00
\.


--
-- Data for Name: sim_logs; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.sim_logs (log_id, build_id, total_cycles, cpi_value) FROM stdin;
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: archreactor
--

COPY public.users (user_id, email, password_hash, name, role, created_at, updated_at) FROM stdin;
e2e_1796807002	e2e_1796807002@example.com	$2b$12$oCL1BOe4RRLo0jzAeOUOtuGBdq2bkmk4zC.wKTz.ikPtjn7Wng88q	E2E Tester	student	2026-12-09 09:03:24.373634+00	2026-12-09 09:03:24.373634+00
backup_sentinel	backup_sentinel@example.com	sentinel_hash_placeholder	Backup Sentinel	student	2026-12-09 09:45:44.63251+00	2026-12-09 09:45:44.63251+00
\.


--
-- Name: alembic_version alembic_version_pkc; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.alembic_version
    ADD CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num);


--
-- Name: assistant_executions assistant_executions_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.assistant_executions
    ADD CONSTRAINT assistant_executions_pkey PRIMARY KEY (execution_id);


--
-- Name: assistant_usage assistant_usage_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.assistant_usage
    ADD CONSTRAINT assistant_usage_pkey PRIMARY KEY (user_id, usage_date);


--
-- Name: builds builds_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.builds
    ADD CONSTRAINT builds_pkey PRIMARY KEY (build_id);


--
-- Name: files files_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.files
    ADD CONSTRAINT files_pkey PRIMARY KEY (file_id);


--
-- Name: hazard_stats hazard_stats_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.hazard_stats
    ADD CONSTRAINT hazard_stats_pkey PRIMARY KEY (stat_id);


--
-- Name: projects projects_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_pkey PRIMARY KEY (project_id);


--
-- Name: sim_logs sim_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.sim_logs
    ADD CONSTRAINT sim_logs_pkey PRIMARY KEY (log_id);


--
-- Name: files uq_files_project_title; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.files
    ADD CONSTRAINT uq_files_project_title UNIQUE (project_id, title);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- Name: ix_assistant_execution_expires; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_assistant_execution_expires ON public.assistant_executions USING btree (expires_at);


--
-- Name: ix_assistant_execution_owner_created; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_assistant_execution_owner_created ON public.assistant_executions USING btree (user_id, created_at);


--
-- Name: ix_builds_file_id; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_builds_file_id ON public.builds USING btree (file_id);


--
-- Name: ix_files_project_id; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_files_project_id ON public.files USING btree (project_id);


--
-- Name: ix_hazard_stats_log_id; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_hazard_stats_log_id ON public.hazard_stats USING btree (log_id);


--
-- Name: ix_projects_user_id; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_projects_user_id ON public.projects USING btree (user_id);


--
-- Name: ix_sim_logs_build_id; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE INDEX ix_sim_logs_build_id ON public.sim_logs USING btree (build_id);


--
-- Name: ix_users_email; Type: INDEX; Schema: public; Owner: archreactor
--

CREATE UNIQUE INDEX ix_users_email ON public.users USING btree (email);


--
-- Name: assistant_executions assistant_executions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.assistant_executions
    ADD CONSTRAINT assistant_executions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON DELETE CASCADE;


--
-- Name: builds builds_file_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.builds
    ADD CONSTRAINT builds_file_id_fkey FOREIGN KEY (file_id) REFERENCES public.files(file_id) ON DELETE CASCADE;


--
-- Name: files files_project_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.files
    ADD CONSTRAINT files_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects(project_id) ON DELETE CASCADE;


--
-- Name: hazard_stats hazard_stats_log_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.hazard_stats
    ADD CONSTRAINT hazard_stats_log_id_fkey FOREIGN KEY (log_id) REFERENCES public.sim_logs(log_id) ON DELETE CASCADE;


--
-- Name: projects projects_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.projects
    ADD CONSTRAINT projects_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id) ON DELETE CASCADE;


--
-- Name: sim_logs sim_logs_build_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: archreactor
--

ALTER TABLE ONLY public.sim_logs
    ADD CONSTRAINT sim_logs_build_id_fkey FOREIGN KEY (build_id) REFERENCES public.builds(build_id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict rhOxxkZmbyccxdKdXEOhUJOdyW0aBLszNeePFpnDC3xTJD7Ba9zs2Hzn3YXY2BZ

