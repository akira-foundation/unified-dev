CREATE TABLE agent_accounts (
    id TEXT PRIMARY KEY,
    provider TEXT NOT NULL,
    directory TEXT NOT NULL,
    is_default INTEGER NOT NULL DEFAULT 0,
    label TEXT NOT NULL DEFAULT '',
    created_at REAL NOT NULL
);
CREATE TABLE repos (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    path TEXT NOT NULL UNIQUE,
    default_branch TEXT NOT NULL DEFAULT 'main',
    accent TEXT NOT NULL DEFAULT '4C8DF6',
    sort_order INTEGER NOT NULL DEFAULT 0,
    collapsed INTEGER NOT NULL DEFAULT 0,
    created_at REAL NOT NULL
, icon_path TEXT, icon_source TEXT NOT NULL DEFAULT 'undetected', hidden INTEGER NOT NULL DEFAULT 0, account_id TEXT REFERENCES agent_accounts(id) ON DELETE SET NULL);
CREATE TABLE workspaces (
    id TEXT PRIMARY KEY,
    repo_id TEXT NOT NULL REFERENCES repos(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    branch TEXT NOT NULL,
    path TEXT NOT NULL,
    base_branch TEXT NOT NULL,
    state TEXT NOT NULL DEFAULT 'active',
    setup_state TEXT NOT NULL DEFAULT 'pending',
    setup_log TEXT NOT NULL DEFAULT '',
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at REAL NOT NULL,
    last_activity_at REAL NOT NULL,
    archived_at REAL,
    additions INTEGER NOT NULL DEFAULT 0,
    deletions INTEGER NOT NULL DEFAULT 0,
    changed_files INTEGER NOT NULL DEFAULT 0,
    unread INTEGER NOT NULL DEFAULT 0,
    pinned INTEGER NOT NULL DEFAULT 0
, colour TEXT, parent_workspace_id TEXT, spawn_tool_use_id TEXT, port INTEGER NOT NULL DEFAULT 0, pull_request_number INTEGER, account_id TEXT REFERENCES agent_accounts(id) ON DELETE SET NULL);
CREATE INDEX workspaces_repo ON workspaces(repo_id, state);
CREATE TABLE messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    seq INTEGER NOT NULL,
    kind TEXT NOT NULL,
    payload BLOB NOT NULL,
    created_at REAL NOT NULL,
    duration_ms INTEGER,
    ref_id TEXT
);
CREATE INDEX messages_session ON messages(session_id, seq);
CREATE INDEX messages_ref ON messages(session_id, ref_id);
CREATE TABLE terminal_tabs (
    id TEXT PRIMARY KEY,
    workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE settings (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
CREATE TABLE drafts (
    session_id TEXT PRIMARY KEY,
    body TEXT NOT NULL
);
CREATE UNIQUE INDEX messages_session_seq ON messages(session_id, seq);
CREATE TABLE review_comments (
    id TEXT PRIMARY KEY,
    workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
    file_path TEXT NOT NULL,
    side TEXT NOT NULL DEFAULT 'new',
    line INTEGER NOT NULL,
    line_text TEXT NOT NULL DEFAULT '',
    context_before TEXT NOT NULL DEFAULT '[]',
    context_after TEXT NOT NULL DEFAULT '[]',
    body TEXT NOT NULL,
    created_at REAL NOT NULL,
    attached INTEGER NOT NULL DEFAULT 1
, span INTEGER NOT NULL DEFAULT 1);
CREATE INDEX review_comments_workspace
    ON review_comments(workspace_id, file_path, line);
CREATE TABLE permission_grants (
    id TEXT PRIMARY KEY,
    repo_id TEXT NOT NULL REFERENCES repos(id) ON DELETE CASCADE,
    tool_name TEXT NOT NULL,
    rule_content TEXT NOT NULL DEFAULT '',
    granted_at REAL NOT NULL,
    last_used_at REAL,
    use_count INTEGER NOT NULL DEFAULT 0,
    granted_for TEXT NOT NULL DEFAULT ''
);
CREATE UNIQUE INDEX permission_grants_rule
    ON permission_grants(repo_id, tool_name, rule_content);
CREATE TABLE permission_asks (
    id TEXT PRIMARY KEY,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    tool_use_id TEXT NOT NULL DEFAULT '',
    payload BLOB NOT NULL,
    created_at REAL NOT NULL,
    resolved_at REAL,
    decision TEXT
);
CREATE INDEX permission_asks_pending
    ON permission_asks(session_id, resolved_at);
CREATE INDEX workspaces_parent
    ON workspaces(parent_workspace_id);
CREATE INDEX workspaces_spawn_tool_use
    ON workspaces(spawn_tool_use_id);
CREATE TABLE deliveries (
    id TEXT PRIMARY KEY,
    target_session_id TEXT NOT NULL,
    source_workspace_id TEXT,
    kind TEXT NOT NULL DEFAULT 'owner',
    verdict TEXT,
    body TEXT NOT NULL,
    created_at REAL NOT NULL,
    delivered_at REAL,
    delivered_seq INTEGER
, crew_payload BLOB, interaction_mode TEXT, delivery_state TEXT NOT NULL DEFAULT 'pending', provider_turn_id TEXT);
CREATE INDEX deliveries_pending
    ON deliveries(target_session_id, delivered_at);
CREATE TABLE oceans (
    slug TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    latitude REAL NOT NULL,
    longitude REAL NOT NULL,
    used_at REAL
);
CREATE VIRTUAL TABLE message_search USING fts5(
    body,
    tokenize = 'porter unicode61 remove_diacritics 2'
)
/* message_search(body) */;
CREATE TRIGGER messages_search_delete
AFTER DELETE ON messages BEGIN
    DELETE FROM message_search WHERE rowid = old.id;
END;
CREATE TABLE workspace_notes (
    workspace_id TEXT PRIMARY KEY REFERENCES workspaces(id) ON DELETE CASCADE,
    body TEXT NOT NULL,
    updated_at REAL NOT NULL
);
CREATE TABLE agent_quotas (
    provider TEXT NOT NULL,
    window_key TEXT NOT NULL,
    window_label TEXT NOT NULL,
    window_seconds REAL,
    used REAL,
    limit_value REAL,
    unit TEXT,
    resets_at REAL,
    observed_at REAL NOT NULL,
    PRIMARY KEY (provider, window_key)
);
CREATE TABLE quick_prompt (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    symbol TEXT NOT NULL,
    text TEXT NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at REAL NOT NULL
, sends_immediately INTEGER NOT NULL DEFAULT 0, opens_new_chat INTEGER NOT NULL DEFAULT 0);
CREATE TABLE "sessions" (
    id TEXT PRIMARY KEY,
    workspace_id TEXT REFERENCES workspaces(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    agent_session_id TEXT,
    model TEXT NOT NULL DEFAULT 'opus',
    effort TEXT NOT NULL DEFAULT 'high',
    agent_kind TEXT NOT NULL DEFAULT 'claudeCode',
    permission_mode TEXT NOT NULL DEFAULT 'acceptEdits',
    state TEXT NOT NULL DEFAULT 'idle',
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL,
    archived_at REAL,
    last_read_seq INTEGER NOT NULL DEFAULT 0,
    input_tokens INTEGER NOT NULL DEFAULT 0,
    output_tokens INTEGER NOT NULL DEFAULT 0,
    cost_usd REAL NOT NULL DEFAULT 0,
    context_tokens INTEGER NOT NULL DEFAULT 0
, parent_session_id TEXT, side_conversation_parent_id TEXT, interaction_mode TEXT NOT NULL DEFAULT 'build', account_id TEXT REFERENCES agent_accounts(id) ON DELETE SET NULL);
CREATE INDEX sessions_workspace ON sessions(workspace_id);
CREATE INDEX sessions_parent ON sessions(parent_session_id);
CREATE TABLE reviewed_files (
    workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
    file_path TEXT NOT NULL,
    fingerprint TEXT NOT NULL,
    viewed_at REAL NOT NULL,
    PRIMARY KEY (workspace_id, file_path)
);
CREATE INDEX sessions_side_parent ON sessions(side_conversation_parent_id);
CREATE TRIGGER sessions_keep_side_conversations
AFTER UPDATE OF archived_at ON sessions
WHEN NEW.archived_at IS NOT NULL
BEGIN
    UPDATE sessions SET side_conversation_parent_id = NULL
    WHERE side_conversation_parent_id = NEW.id;
END;
CREATE TABLE workspace_messages (
    id TEXT PRIMARY KEY,
    source_workspace_id TEXT,
    source_workspace_name TEXT NOT NULL DEFAULT '',
    source_project_name TEXT NOT NULL DEFAULT '',
    source_session_id TEXT,
    source_chat TEXT NOT NULL DEFAULT '',
    target_workspace_id TEXT,
    target_workspace_name TEXT NOT NULL DEFAULT '',
    target_project_name TEXT NOT NULL DEFAULT '',
    target_session_id TEXT,
    target_chat TEXT NOT NULL DEFAULT '',
    reply_session_id TEXT,
    body TEXT NOT NULL,
    delivery_id TEXT,
    state TEXT NOT NULL,
    created_at REAL NOT NULL,
    delivered_at REAL
, notify_when_done INTEGER NOT NULL DEFAULT 0);
CREATE INDEX workspace_messages_delivery ON workspace_messages(delivery_id);
CREATE INDEX workspace_messages_route
    ON workspace_messages(source_workspace_id, target_workspace_id, state);
CREATE TABLE workspace_drafts (
    repo_id TEXT PRIMARY KEY REFERENCES repos(id) ON DELETE CASCADE,
    starting_point TEXT NOT NULL,
    prompt TEXT NOT NULL DEFAULT '',
    controls TEXT,
    attachment_key TEXT NOT NULL,
    updated_at REAL NOT NULL
, creating_as TEXT);
CREATE TABLE work_suggestions (
    id TEXT PRIMARY KEY,
    workspace_id TEXT REFERENCES workspaces(id) ON DELETE CASCADE,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    anchor_seq INTEGER,
    title TEXT NOT NULL,
    why TEXT NOT NULL,
    prompt TEXT NOT NULL,
    target_kind TEXT NOT NULL,
    target_value TEXT NOT NULL DEFAULT '',
    state TEXT NOT NULL,
    started_id TEXT,
    started_name TEXT,
    failure TEXT,
    created_at REAL NOT NULL,
    decided_at REAL
);
CREATE INDEX work_suggestions_workspace ON work_suggestions(workspace_id);
CREATE INDEX work_suggestions_undecided ON work_suggestions(workspace_id, session_id)
    WHERE state IN ('pending', 'starting');
CREATE INDEX work_suggestions_session ON work_suggestions(session_id);
CREATE TABLE workspace_done_watches (
    id TEXT PRIMARY KEY,
    message_id TEXT,
    watcher_session_id TEXT NOT NULL,
    target_workspace_id TEXT NOT NULL,
    target_workspace_name TEXT NOT NULL DEFAULT '',
    target_project_name TEXT NOT NULL DEFAULT '',
    target_session_id TEXT,
    target_chat TEXT NOT NULL DEFAULT '',
    created_at REAL NOT NULL,
    notified_at REAL
);
CREATE INDEX workspace_done_watches_target
    ON workspace_done_watches(target_workspace_id, notified_at);
CREATE TABLE usage_files (
    path TEXT PRIMARY KEY,
    provider TEXT NOT NULL,
    size INTEGER NOT NULL,
    modified_at REAL NOT NULL,
    read_offset INTEGER NOT NULL DEFAULT 0,
    carried_model TEXT NOT NULL DEFAULT '',
    carried_directory TEXT NOT NULL DEFAULT '',
    carried_discarding INTEGER NOT NULL DEFAULT 0,
    read_at REAL NOT NULL
);
CREATE TABLE usage_turns (
    provider TEXT NOT NULL,
    turn_key TEXT NOT NULL,
    file TEXT NOT NULL,
    day REAL NOT NULL,
    model TEXT NOT NULL,
    directory TEXT NOT NULL,
    price_tier INTEGER NOT NULL DEFAULT 0,
    fresh_input INTEGER NOT NULL DEFAULT 0,
    cache_read INTEGER NOT NULL DEFAULT 0,
    cache_write_short INTEGER NOT NULL DEFAULT 0,
    cache_write_long INTEGER NOT NULL DEFAULT 0,
    output INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (provider, turn_key)
);
CREATE INDEX usage_turns_day ON usage_turns(day);
CREATE INDEX usage_turns_file ON usage_turns(file);
PRAGMA user_version = 35;
