#!/usr/bin/env zsh

# Tests for the T3 Code provider
source "${0:A:h}/../test_helper.zsh"
source "$PLUGIN_DIR/lib/config.zsh"
source "$PLUGIN_DIR/lib/context.zsh"
source "$PLUGIN_DIR/lib/providers/t3.zsh"
source "$PLUGIN_DIR/lib/utils.zsh"

# Fake CLIs are real executables because the provider runs them through env.
# Each one logs its arguments and CLAUDE_CONFIG_DIR, prints $FAKE_OUTPUT,
# writes $FAKE_STDERR to stderr, and exits with $FAKE_EXIT.
make_fake_cli() {
    local name="$1"
    cat > "$T3_TEST_BIN/$name" <<'EOF'
#!/bin/sh
log="$T3_TEST_LOG"
printf '%s\n' "--- $(basename "$0")" >> "$log"
printf 'CLAUDE_CONFIG_DIR=%s\n' "$CLAUDE_CONFIG_DIR" >> "$log"
for arg in "$@"; do
    printf 'ARG=%s\n' "$arg" >> "$log"
done
[ -n "$FAKE_STDERR" ] && printf '%s\n' "$FAKE_STDERR" >&2
printf '%s' "$FAKE_OUTPUT"
exit "${FAKE_EXIT:-0}"
EOF
    chmod +x "$T3_TEST_BIN/$name"
}

setup_t3_test() {
    setup_test_env
    export ZSH_AI_PROVIDER="t3"
    export ZSH_AI_T3_PROVIDER="claudeAgent"
    export ZSH_AI_T3_MODEL=""
    T3_TEST_DIR=$(mktemp -d)
    T3_TEST_BIN="$T3_TEST_DIR/bin"
    mkdir -p "$T3_TEST_BIN"
    export T3_TEST_LOG="$T3_TEST_DIR/log"
    export ZSH_AI_T3_SETTINGS="$T3_TEST_DIR/settings.json"
    export FAKE_OUTPUT="ls -la"
    export FAKE_EXIT=0
    export FAKE_STDERR=""
    unset CLAUDE_CONFIG_DIR
    T3_TEST_OLD_PATH="$PATH"
    export PATH="$T3_TEST_BIN:$PATH"
    make_fake_cli claude
}

teardown_t3_test() {
    export PATH="$T3_TEST_OLD_PATH"
    rm -rf "$T3_TEST_DIR"
    teardown_test_env
    unset ZSH_AI_T3_PROVIDER ZSH_AI_T3_MODEL ZSH_AI_T3_SETTINGS
    unset T3_TEST_DIR T3_TEST_BIN T3_TEST_LOG T3_TEST_OLD_PATH FAKE_OUTPUT FAKE_EXIT FAKE_STDERR
}

write_settings() {
    print -r -- "$1" > "$ZSH_AI_T3_SETTINGS"
}

test_claude_runs_one_off_without_tools() {
    setup_t3_test

    local result
    result=$(_zsh_ai_query_t3 "list files")
    assert_equals "$?" "0"
    assert_equals "$result" "ls -la"
    local log=$(cat "$T3_TEST_LOG")
    assert_contains "$log" "--- claude"
    assert_contains "$log" $'ARG=-p\n'
    assert_contains "$log" $'ARG=--tools\nARG=\n'
    assert_contains "$log" "ARG=--no-session-persistence"
    assert_contains "$log" "ARG=--strict-mcp-config"
    assert_contains "$log" $'ARG=--setting-sources\nARG=\n'
    assert_contains "$log" "ARG=--disable-slash-commands"
    assert_contains "$log" $'ARG=--model\nARG=claude-haiku-5-5'
    assert_contains "$log" "zsh command generator"
    assert_contains "$log" $'ARG=--\nARG=list files'

    teardown_t3_test
}

test_uses_t3_binary_and_home_for_claude() {
    setup_t3_test
    make_fake_cli my-claude
    write_settings '{"providerInstances":{"claudeAgent":{"driver":"claudeAgent","enabled":true,"config":{"binaryPath":"'"$T3_TEST_BIN"'/my-claude","homePath":"~/.claude-work"}}}}'

    _zsh_ai_query_t3 "list files" >/dev/null
    local log=$(cat "$T3_TEST_LOG")
    assert_contains "$log" "--- my-claude"
    assert_contains "$log" "CLAUDE_CONFIG_DIR=$HOME/.claude-work"

    teardown_t3_test
}

test_maps_provider_aliases() {
    local alias
    for alias in anthropic claude claudeAgent CLAUDE; do
        setup_t3_test
        export ZSH_AI_T3_PROVIDER="$alias"
        _zsh_ai_query_t3 "where am I" >/dev/null
        assert_equals "$?" "0"
        assert_contains "$(cat "$T3_TEST_LOG")" "--- claude"
        teardown_t3_test
    done
}

test_uses_custom_instance_driver_from_settings() {
    setup_t3_test
    export ZSH_AI_T3_PROVIDER="claudeWork"
    write_settings '{"providerInstances":{"claudeWork":{"driver":"claudeAgent","config":{"homePath":"~/.claude-t3/work"}}}}'

    _zsh_ai_query_t3 "where am I" >/dev/null
    assert_equals "$?" "0"
    local log=$(cat "$T3_TEST_LOG")
    assert_contains "$log" "--- claude"
    assert_contains "$log" "CLAUDE_CONFIG_DIR=$HOME/.claude-t3/work"
    assert_contains "$log" $'ARG=--model\nARG=claude-haiku-5-5'

    teardown_t3_test
}

test_effective_model_resolves_custom_instance_driver() {
    setup_t3_test
    write_settings '{"providerInstances":{"claudeWork":{"driver":"claudeAgent"},"codex":{"driver":"codex"}}}'

    export ZSH_AI_T3_PROVIDER="claudeWork"
    export ZSH_AI_T3_MODEL=""
    assert_equals "$(_zsh_ai_t3_effective_model)" "claude-haiku-5-5"

    export ZSH_AI_T3_MODEL="custom-model"
    assert_equals "$(_zsh_ai_t3_effective_model)" "custom-model"

    export ZSH_AI_T3_PROVIDER="codex"
    export ZSH_AI_T3_MODEL=""
    assert_equals "$(_zsh_ai_t3_effective_model)" ""

    export ZSH_AI_T3_PROVIDER="unknownInstance"
    assert_equals "$(_zsh_ai_t3_effective_model)" ""

    teardown_t3_test
}

test_uses_configured_model() {
    setup_t3_test
    export ZSH_AI_T3_MODEL="claude-sonnet-5-5"

    _zsh_ai_query_t3 "where am I" >/dev/null
    assert_contains "$(cat "$T3_TEST_LOG")" $'ARG=--model\nARG=claude-sonnet-5-5'

    teardown_t3_test
}

test_handles_query_starting_with_dash() {
    setup_t3_test

    local result
    result=$(_zsh_ai_query_t3 "--version flag for git")
    assert_equals "$?" "0"
    assert_equals "$result" "ls -la"
    assert_contains "$(cat "$T3_TEST_LOG")" $'ARG=--\nARG=--version flag for git'

    teardown_t3_test
}

test_rejects_disabled_instance() {
    setup_t3_test
    write_settings '{"providerInstances":{"claudeAgent":{"driver":"claudeAgent","enabled":false}}}'

    local result
    result=$(_zsh_ai_query_t3 "where am I")
    assert_equals "$?" "1"
    assert_contains "$result" "disabled"
    [[ ! -e "$T3_TEST_LOG" ]] || { echo "CLI should not run"; TEST_FAILED=1; }

    teardown_t3_test
}

test_rejects_unsupported_drivers() {
    local provider result
    for provider in codex gemini cursor; do
        setup_t3_test
        export ZSH_AI_T3_PROVIDER="$provider"
        write_settings '{"providerInstances":{"codex":{"driver":"codex"},"gemini":{"driver":"gemini"},"cursor":{"driver":"cursor"}}}'

        result=$(_zsh_ai_query_t3 "where am I")
        assert_equals "$?" "1"
        assert_contains "$result" "not supported"
        [[ ! -e "$T3_TEST_LOG" ]] || { echo "CLI should not run for $provider"; TEST_FAILED=1; }

        teardown_t3_test
    done
}

test_reports_missing_binary() {
    setup_t3_test
    write_settings '{"providerInstances":{"claudeAgent":{"driver":"claudeAgent","config":{"binaryPath":"/nonexistent/claude"}}}}'

    local result
    result=$(_zsh_ai_query_t3 "where am I")
    assert_equals "$?" "1"
    assert_contains "$result" "'/nonexistent/claude' not found"

    teardown_t3_test
}

test_ignores_invalid_settings() {
    setup_t3_test
    write_settings 'not json'

    local result
    result=$(_zsh_ai_query_t3 "list files")
    assert_equals "$?" "0"
    assert_equals "$result" "ls -la"

    teardown_t3_test
}

test_reports_cli_failure_with_stderr() {
    setup_t3_test
    FAKE_OUTPUT=""
    FAKE_EXIT=1
    FAKE_STDERR=$'some log\nNot logged in. Run claude auth login.'

    local result
    result=$(_zsh_ai_query_t3 "list files")
    assert_equals "$?" "1"
    assert_equals "$result" "Error: claude failed (exit 1). Not logged in. Run claude auth login."

    teardown_t3_test
}

test_preserves_literal_cli_error_output() {
    setup_t3_test
    local canary="$T3_TEST_DIR/canary"
    FAKE_OUTPUT=""
    FAKE_EXIT=1
    FAKE_STDERR='failed: $(touch "'"$canary"'") `touch "'"${canary}_bt"'"` \n %n'

    local result
    result=$(_zsh_ai_query_t3 "list files")
    assert_equals "$?" "1"
    [[ ! -e "$canary" && ! -e "${canary}_bt" ]] || { echo "Error text executed a command"; TEST_FAILED=1; }
    assert_equals "$result" "Error: claude failed (exit 1). $FAKE_STDERR"

    teardown_t3_test
}

test_reports_empty_reply() {
    local output result
    for output in "" "   "; do
        setup_t3_test
        FAKE_OUTPUT="$output"
        result=$(_zsh_ai_query_t3 "list files")
        assert_equals "$?" "1"
        assert_contains "$result" "empty reply"
        teardown_t3_test
    done
}

test_cleans_reply() {
    local output result
    for output in $'```zsh\nls -la\n```' '`ls -la`' $'  ls -la \n'; do
        setup_t3_test
        FAKE_OUTPUT="$output"
        result=$(_zsh_ai_query_t3 "list files")
        assert_equals "$?" "0"
        assert_equals "$result" "ls -la"
        teardown_t3_test
    done
}

test_keeps_unicode_reply() {
    setup_t3_test
    FAKE_OUTPUT="echo 'café'"

    local result
    result=$(_zsh_ai_query_t3 "print café")
    assert_equals "$result" "echo 'café'"

    teardown_t3_test
}

test_works_with_noclobber() {
    setup_t3_test
    local result
    result=$(setopt noclobber; _zsh_ai_query_t3 "list files" 2>&1)
    assert_equals "$?" "0"
    assert_equals "$result" "ls -la"
    teardown_t3_test
}

echo "Running T3 provider tests..."
run_test "Claude runs one-off without tools" test_claude_runs_one_off_without_tools
run_test "Uses T3 binary and home for Claude" test_uses_t3_binary_and_home_for_claude
run_test "Maps provider aliases" test_maps_provider_aliases
run_test "Uses custom instance driver from settings" test_uses_custom_instance_driver_from_settings
run_test "Effective model resolves custom instance driver" test_effective_model_resolves_custom_instance_driver
run_test "Uses configured model" test_uses_configured_model
run_test "Handles query starting with dash" test_handles_query_starting_with_dash
run_test "Rejects disabled instance" test_rejects_disabled_instance
run_test "Rejects unsupported drivers" test_rejects_unsupported_drivers
run_test "Reports missing binary" test_reports_missing_binary
run_test "Ignores invalid settings" test_ignores_invalid_settings
run_test "Reports CLI failure with stderr" test_reports_cli_failure_with_stderr
run_test "Preserves literal CLI error output" test_preserves_literal_cli_error_output
run_test "Reports empty reply" test_reports_empty_reply
run_test "Cleans reply" test_cleans_reply
run_test "Keeps unicode reply" test_keeps_unicode_reply
run_test "Works with noclobber set" test_works_with_noclobber
finish_tests
