-- onboarding-service's tables, generated from its GORM AutoMigrate with pg_dump (IT-147). Don't edit by hand.

CREATE TABLE public.onboarding_email_settings (
    id bigint NOT NULL,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    deleted_at timestamp with time zone,
    start_intro_text text DEFAULT ''::text NOT NULL,
    confirm_intro_text text DEFAULT ''::text NOT NULL,
    account_intro_text text DEFAULT ''::text NOT NULL,
    mattermost_intro_text text DEFAULT ''::text NOT NULL,
    contract_intro_text text DEFAULT ''::text NOT NULL,
    contract_url text DEFAULT ''::text NOT NULL,
    bylaws_url text DEFAULT ''::text NOT NULL,
    luma_kickoff_url text DEFAULT ''::text NOT NULL,
    updated_by_email text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE public.onboarding_email_settings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.onboarding_email_settings_id_seq OWNED BY public.onboarding_email_settings.id;

CREATE TABLE public.onboarding_records (
    id bigint NOT NULL,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    deleted_at timestamp with time zone,
    application_id text,
    first_name text NOT NULL,
    last_name text NOT NULL,
    personal_email text NOT NULL,
    assigned_team text NOT NULL,
    state text DEFAULT 'notified'::text NOT NULL,
    kth_email text DEFAULT ''::text,
    kthais_email text DEFAULT ''::text,
    failure_reason text DEFAULT ''::text
);

CREATE SEQUENCE public.onboarding_records_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.onboarding_records_id_seq OWNED BY public.onboarding_records.id;

CREATE TABLE public.onboarding_tokens (
    id bigint NOT NULL,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    deleted_at timestamp with time zone,
    onboarding_record_id bigint NOT NULL,
    purpose text NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    used_at timestamp with time zone
);

CREATE SEQUENCE public.onboarding_tokens_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE public.onboarding_tokens_id_seq OWNED BY public.onboarding_tokens.id;

ALTER TABLE ONLY public.onboarding_email_settings ALTER COLUMN id SET DEFAULT nextval('public.onboarding_email_settings_id_seq'::regclass);

ALTER TABLE ONLY public.onboarding_records ALTER COLUMN id SET DEFAULT nextval('public.onboarding_records_id_seq'::regclass);

ALTER TABLE ONLY public.onboarding_tokens ALTER COLUMN id SET DEFAULT nextval('public.onboarding_tokens_id_seq'::regclass);

ALTER TABLE ONLY public.onboarding_email_settings
    ADD CONSTRAINT onboarding_email_settings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.onboarding_records
    ADD CONSTRAINT onboarding_records_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.onboarding_tokens
    ADD CONSTRAINT onboarding_tokens_pkey PRIMARY KEY (id);

CREATE INDEX idx_onboarding_email_settings_deleted_at ON public.onboarding_email_settings USING btree (deleted_at);

CREATE UNIQUE INDEX idx_onboarding_records_application_id ON public.onboarding_records USING btree (application_id);

CREATE INDEX idx_onboarding_records_deleted_at ON public.onboarding_records USING btree (deleted_at);

CREATE INDEX idx_onboarding_tokens_deleted_at ON public.onboarding_tokens USING btree (deleted_at);

CREATE INDEX idx_onboarding_tokens_onboarding_record_id ON public.onboarding_tokens USING btree (onboarding_record_id);

CREATE UNIQUE INDEX idx_onboarding_tokens_token_hash ON public.onboarding_tokens USING btree (token_hash);

