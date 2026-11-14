--
-- PostgreSQL database dump
--


-- Dumped from database version 16.14
-- Dumped by pg_dump version 16.14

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

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.accounts (
    id character varying(36) NOT NULL,
    email character varying(254) NOT NULL,
    username character varying(40) NOT NULL,
    bundle json NOT NULL,
    auth_public_key character varying(64) NOT NULL,
    signing_public_key character varying(64) NOT NULL,
    receiving_public_key character varying(64) NOT NULL,
    revision integer NOT NULL,
    share_met_history boolean NOT NULL,
    met_min_version integer NOT NULL,
    close_min_version integer NOT NULL,
    plan character varying(16) NOT NULL,
    profile_status character varying(24) NOT NULL,
    public_profile json NOT NULL,
    created_at timestamp with time zone NOT NULL
);


--
-- Name: alembic_version; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.alembic_version (
    version_num character varying(32) NOT NULL
);


--
-- Name: archive_grants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.archive_grants (
    epoch_id character varying(36) NOT NULL,
    recipient_id character varying(36) NOT NULL,
    packet json NOT NULL
);


--
-- Name: attachments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.attachments (
    id character varying(36) NOT NULL,
    owner_id character varying(36) NOT NULL,
    conversation_id character varying(36),
    purpose character varying(16) NOT NULL,
    size bigint NOT NULL,
    digest character varying(64) NOT NULL,
    status character varying(16) NOT NULL,
    expires_at timestamp with time zone,
    created_at timestamp with time zone NOT NULL
);


--
-- Name: audience_epochs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audience_epochs (
    id character varying(36) NOT NULL,
    owner_id character varying(36) NOT NULL,
    kind character varying(8) NOT NULL,
    version integer NOT NULL,
    owner_envelope json NOT NULL,
    signed_manifest json NOT NULL
);


--
-- Name: audience_grants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.audience_grants (
    epoch_id character varying(36) NOT NULL,
    recipient_id character varying(36) NOT NULL,
    packet json NOT NULL
);


--
-- Name: challenges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.challenges (
    id character varying(36) NOT NULL,
    account_id character varying(36),
    payload json NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    used boolean NOT NULL
);


--
-- Name: chat_epochs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chat_epochs (
    id character varying(36) NOT NULL,
    conversation_id character varying(36) NOT NULL,
    manifest json NOT NULL
);


--
-- Name: chat_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.chat_messages (
    id character varying(36) NOT NULL,
    conversation_id character varying(36) NOT NULL,
    sequence integer NOT NULL,
    sender_id character varying(36) NOT NULL,
    kind character varying(16) NOT NULL,
    epoch_id character varying(36),
    destination_id character varying(36),
    packet json NOT NULL,
    request_hash character varying(64) NOT NULL,
    created_at timestamp with time zone NOT NULL,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: connection_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.connection_requests (
    id character varying(36) NOT NULL,
    sender_id character varying(36) NOT NULL,
    recipient_id character varying(36) NOT NULL,
    state character varying(16) NOT NULL,
    signed_request json NOT NULL,
    signed_acceptance json
);


--
-- Name: connections; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.connections (
    owner_id character varying(36) NOT NULL,
    peer_id character varying(36) NOT NULL,
    active boolean NOT NULL,
    close boolean NOT NULL,
    min_met_version integer NOT NULL,
    min_close_version integer NOT NULL,
    request_id character varying(36) NOT NULL
);


--
-- Name: conversation_members; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversation_members (
    conversation_id character varying(36) NOT NULL,
    account_id character varying(36) NOT NULL,
    active boolean NOT NULL
);


--
-- Name: conversations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.conversations (
    id character varying(36) NOT NULL,
    owner_id character varying(36) NOT NULL,
    adapter character varying(12) NOT NULL,
    sequence integer NOT NULL,
    epoch_id character varying(36)
);


--
-- Name: device_packages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.device_packages (
    id character varying(36) NOT NULL,
    account_id character varying(36) NOT NULL,
    device_id character varying(36) NOT NULL,
    claimed_by character varying(36),
    adapter character varying(12) NOT NULL,
    package json NOT NULL
);


--
-- Name: device_pairs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.device_pairs (
    id character varying(36) NOT NULL,
    receiving_public_key character varying(64) NOT NULL,
    poll_token_hash character varying(64) NOT NULL,
    account_id character varying(36),
    approved_packet json,
    expires_at timestamp with time zone NOT NULL,
    claimed boolean NOT NULL
);


--
-- Name: email_verifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.email_verifications (
    id character varying(36) NOT NULL,
    email character varying(254) NOT NULL,
    verifier character varying(64) NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    attempts integer NOT NULL,
    used boolean NOT NULL
);


--
-- Name: encrypted_records; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.encrypted_records (
    owner_id character varying(36) NOT NULL,
    id character varying(36) NOT NULL,
    purpose character varying(24) NOT NULL,
    revision integer NOT NULL,
    envelope json NOT NULL,
    updated_at timestamp with time zone NOT NULL
);


--
-- Name: event_attendance; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.event_attendance (
    event_id character varying(36) NOT NULL,
    account_id character varying(36) NOT NULL
);


--
-- Name: events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.events (
    id character varying(36) NOT NULL,
    owner_id character varying(36) NOT NULL,
    title character varying(200) NOT NULL,
    description character varying(4000) NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    external_url character varying(2000)
);


--
-- Name: follows; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.follows (
    owner_id character varying(36) NOT NULL,
    peer_id character varying(36) NOT NULL
);


--
-- Name: login_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_sessions (
    token_hash character varying(64) NOT NULL,
    account_id character varying(36) NOT NULL,
    expires_at timestamp with time zone NOT NULL
);


--
-- Name: outbox; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.outbox (
    id bigint NOT NULL,
    topic character varying(32) NOT NULL,
    object_id character varying(36) NOT NULL,
    created_at timestamp with time zone NOT NULL,
    delivered_at timestamp with time zone
);


--
-- Name: outbox_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.outbox ALTER COLUMN id ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.outbox_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: passkeys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.passkeys (
    id character varying(1500) NOT NULL,
    account_id character varying(36) NOT NULL,
    public_key character varying(3000) NOT NULL,
    sign_count bigint NOT NULL,
    prf_salt character varying(64) NOT NULL,
    wrapper json,
    verified boolean NOT NULL
);


--
-- Name: posts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.posts (
    id character varying(36) NOT NULL,
    sequence bigint NOT NULL,
    author_id character varying(36) NOT NULL,
    parent_id character varying(36),
    root_id character varying(36) NOT NULL,
    epoch_id character varying(36),
    visibility character varying(8) NOT NULL,
    header json NOT NULL,
    signature character varying(128) NOT NULL,
    notice_signature character varying(128) NOT NULL,
    payload json NOT NULL,
    wrapped_key json,
    status character varying(24) NOT NULL,
    request_hash character varying(64) NOT NULL,
    created_at timestamp with time zone NOT NULL
);


--
-- Name: posts_sequence_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.posts ALTER COLUMN sequence ADD GENERATED BY DEFAULT AS IDENTITY (
    SEQUENCE NAME public.posts_sequence_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: accounts accounts_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_email_key UNIQUE (email);


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);


--
-- Name: accounts accounts_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_username_key UNIQUE (username);


--
-- Name: alembic_version alembic_version_pkc; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alembic_version
    ADD CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num);


--
-- Name: archive_grants archive_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.archive_grants
    ADD CONSTRAINT archive_grants_pkey PRIMARY KEY (epoch_id, recipient_id);


--
-- Name: attachments attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attachments
    ADD CONSTRAINT attachments_pkey PRIMARY KEY (id);


--
-- Name: audience_epochs audience_epochs_owner_id_kind_version_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audience_epochs
    ADD CONSTRAINT audience_epochs_owner_id_kind_version_key UNIQUE (owner_id, kind, version);


--
-- Name: audience_epochs audience_epochs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audience_epochs
    ADD CONSTRAINT audience_epochs_pkey PRIMARY KEY (id);


--
-- Name: audience_grants audience_grants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audience_grants
    ADD CONSTRAINT audience_grants_pkey PRIMARY KEY (epoch_id, recipient_id);


--
-- Name: challenges challenges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.challenges
    ADD CONSTRAINT challenges_pkey PRIMARY KEY (id);


--
-- Name: chat_epochs chat_epochs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_epochs
    ADD CONSTRAINT chat_epochs_pkey PRIMARY KEY (id);


--
-- Name: chat_messages chat_messages_conversation_id_sequence_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_conversation_id_sequence_key UNIQUE (conversation_id, sequence);


--
-- Name: chat_messages chat_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_pkey PRIMARY KEY (id);


--
-- Name: connection_requests connection_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connection_requests
    ADD CONSTRAINT connection_requests_pkey PRIMARY KEY (id);


--
-- Name: connections connections_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connections
    ADD CONSTRAINT connections_pkey PRIMARY KEY (owner_id, peer_id);


--
-- Name: conversation_members conversation_members_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_members
    ADD CONSTRAINT conversation_members_pkey PRIMARY KEY (conversation_id, account_id);


--
-- Name: conversations conversations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_pkey PRIMARY KEY (id);


--
-- Name: device_packages device_packages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_packages
    ADD CONSTRAINT device_packages_pkey PRIMARY KEY (id);


--
-- Name: device_pairs device_pairs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_pairs
    ADD CONSTRAINT device_pairs_pkey PRIMARY KEY (id);


--
-- Name: email_verifications email_verifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.email_verifications
    ADD CONSTRAINT email_verifications_pkey PRIMARY KEY (id);


--
-- Name: encrypted_records encrypted_records_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.encrypted_records
    ADD CONSTRAINT encrypted_records_pkey PRIMARY KEY (owner_id, id);


--
-- Name: event_attendance event_attendance_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_attendance
    ADD CONSTRAINT event_attendance_pkey PRIMARY KEY (event_id, account_id);


--
-- Name: events events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (id);


--
-- Name: follows follows_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.follows
    ADD CONSTRAINT follows_pkey PRIMARY KEY (owner_id, peer_id);


--
-- Name: login_sessions login_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_sessions
    ADD CONSTRAINT login_sessions_pkey PRIMARY KEY (token_hash);


--
-- Name: outbox outbox_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.outbox
    ADD CONSTRAINT outbox_pkey PRIMARY KEY (id);


--
-- Name: passkeys passkeys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.passkeys
    ADD CONSTRAINT passkeys_pkey PRIMARY KEY (id);


--
-- Name: posts posts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.posts
    ADD CONSTRAINT posts_pkey PRIMARY KEY (id);


--
-- Name: ix_attachments_conversation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_attachments_conversation_id ON public.attachments USING btree (conversation_id);


--
-- Name: ix_attachments_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_attachments_expires_at ON public.attachments USING btree (expires_at);


--
-- Name: ix_audience_epochs_owner_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_audience_epochs_owner_id ON public.audience_epochs USING btree (owner_id);


--
-- Name: ix_chat_epochs_conversation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_chat_epochs_conversation_id ON public.chat_epochs USING btree (conversation_id);


--
-- Name: ix_chat_messages_conversation_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_chat_messages_conversation_id ON public.chat_messages USING btree (conversation_id);


--
-- Name: ix_chat_messages_expires_at; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_chat_messages_expires_at ON public.chat_messages USING btree (expires_at);


--
-- Name: ix_device_packages_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_device_packages_account_id ON public.device_packages USING btree (account_id);


--
-- Name: ix_device_packages_claimed_by; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_device_packages_claimed_by ON public.device_packages USING btree (claimed_by);


--
-- Name: ix_device_packages_device_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_device_packages_device_id ON public.device_packages USING btree (device_id);


--
-- Name: ix_email_verifications_email; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_email_verifications_email ON public.email_verifications USING btree (email);


--
-- Name: ix_login_sessions_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_login_sessions_account_id ON public.login_sessions USING btree (account_id);


--
-- Name: ix_passkeys_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_passkeys_account_id ON public.passkeys USING btree (account_id);


--
-- Name: ix_posts_author_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_posts_author_id ON public.posts USING btree (author_id);


--
-- Name: ix_posts_parent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_posts_parent_id ON public.posts USING btree (parent_id);


--
-- Name: ix_posts_root_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_posts_root_id ON public.posts USING btree (root_id);


--
-- Name: ix_posts_sequence; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ix_posts_sequence ON public.posts USING btree (sequence);


--
-- Name: archive_grants archive_grants_epoch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.archive_grants
    ADD CONSTRAINT archive_grants_epoch_id_fkey FOREIGN KEY (epoch_id) REFERENCES public.chat_epochs(id);


--
-- Name: archive_grants archive_grants_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.archive_grants
    ADD CONSTRAINT archive_grants_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.accounts(id);


--
-- Name: attachments attachments_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attachments
    ADD CONSTRAINT attachments_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id);


--
-- Name: attachments attachments_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.attachments
    ADD CONSTRAINT attachments_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: audience_epochs audience_epochs_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audience_epochs
    ADD CONSTRAINT audience_epochs_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: audience_grants audience_grants_epoch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audience_grants
    ADD CONSTRAINT audience_grants_epoch_id_fkey FOREIGN KEY (epoch_id) REFERENCES public.audience_epochs(id);


--
-- Name: audience_grants audience_grants_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.audience_grants
    ADD CONSTRAINT audience_grants_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.accounts(id);


--
-- Name: challenges challenges_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.challenges
    ADD CONSTRAINT challenges_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: chat_epochs chat_epochs_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_epochs
    ADD CONSTRAINT chat_epochs_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id);


--
-- Name: chat_messages chat_messages_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id);


--
-- Name: chat_messages chat_messages_epoch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_epoch_id_fkey FOREIGN KEY (epoch_id) REFERENCES public.chat_epochs(id);


--
-- Name: chat_messages chat_messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.chat_messages
    ADD CONSTRAINT chat_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.accounts(id);


--
-- Name: connection_requests connection_requests_recipient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connection_requests
    ADD CONSTRAINT connection_requests_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES public.accounts(id);


--
-- Name: connection_requests connection_requests_sender_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connection_requests
    ADD CONSTRAINT connection_requests_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES public.accounts(id);


--
-- Name: connections connections_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connections
    ADD CONSTRAINT connections_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: connections connections_peer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connections
    ADD CONSTRAINT connections_peer_id_fkey FOREIGN KEY (peer_id) REFERENCES public.accounts(id);


--
-- Name: connections connections_request_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.connections
    ADD CONSTRAINT connections_request_id_fkey FOREIGN KEY (request_id) REFERENCES public.connection_requests(id);


--
-- Name: conversation_members conversation_members_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_members
    ADD CONSTRAINT conversation_members_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: conversation_members conversation_members_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversation_members
    ADD CONSTRAINT conversation_members_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.conversations(id);


--
-- Name: conversations conversations_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.conversations
    ADD CONSTRAINT conversations_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: device_packages device_packages_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_packages
    ADD CONSTRAINT device_packages_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: device_pairs device_pairs_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.device_pairs
    ADD CONSTRAINT device_pairs_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: encrypted_records encrypted_records_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.encrypted_records
    ADD CONSTRAINT encrypted_records_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: event_attendance event_attendance_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_attendance
    ADD CONSTRAINT event_attendance_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: event_attendance event_attendance_event_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.event_attendance
    ADD CONSTRAINT event_attendance_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.events(id);


--
-- Name: events events_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.events
    ADD CONSTRAINT events_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: follows follows_owner_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.follows
    ADD CONSTRAINT follows_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES public.accounts(id);


--
-- Name: follows follows_peer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.follows
    ADD CONSTRAINT follows_peer_id_fkey FOREIGN KEY (peer_id) REFERENCES public.accounts(id);


--
-- Name: login_sessions login_sessions_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_sessions
    ADD CONSTRAINT login_sessions_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: passkeys passkeys_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.passkeys
    ADD CONSTRAINT passkeys_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);


--
-- Name: posts posts_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.posts
    ADD CONSTRAINT posts_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.accounts(id);


--
-- Name: posts posts_epoch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.posts
    ADD CONSTRAINT posts_epoch_id_fkey FOREIGN KEY (epoch_id) REFERENCES public.audience_epochs(id);


--
-- Name: posts posts_parent_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.posts
    ADD CONSTRAINT posts_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.posts(id);


--
-- PostgreSQL database dump complete
--


