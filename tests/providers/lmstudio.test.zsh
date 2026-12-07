#!/usr/bin/env zsh

source "${0:A:h:h}/test_helper.zsh"
source "$PLUGIN_DIR/lib/config.zsh"
source "$PLUGIN_DIR/lib/context.zsh"
source "$PLUGIN_DIR/lib/utils.zsh"
source "$PLUGIN_DIR/lib/providers/lmstudio.zsh"

mock_lmstudio() {
    mock_curl_response "$1"$'\n'"${2:-200}" 0
}

test_default_config() {
    local ZSH_AI_PROVIDER=lmstudio
    _zsh_ai_validate_config
    assert_equals "$?" 0
    assert_equals "$ZSH_AI_LMSTUDIO_URL" 'http://127.0.0.1:1234/v1/chat/completions'
    assert_not_empty "$ZSH_AI_LMSTUDIO_MODEL"
}

test_uses_models_and_chat_endpoints() (
    local ZSH_AI_PROVIDER=lmstudio
    local ZSH_AI_LMSTUDIO_URL='http://127.0.0.1:9000/v1/chat/completions'
    local ZSH_AI_LMSTUDIO_MODEL='model "quoted"'
    local ZSH_AI_LMSTUDIO_MAX_TOKENS=512
    local request_dir=$(mktemp -d)
    trap 'rm -rf -- "$request_dir"' EXIT

    curl() {
        local -a args=("$@")
        local url="${args[-1]}"
        if [[ "$url" == */models ]]; then
            print -r -- "$url" > "$request_dir/preflight"
            return 0
        fi
        print -r -- "$url" > "$request_dir/url"
        while (( $# )); do
            if [[ "$1" == --data-binary ]]; then
                printf '%s' "$2" > "$request_dir/payload"
                break
            fi
            shift
        done
        printf '%s\n200' '{"choices":[{"message":{"content":"git status"},"finish_reason":"stop"}]}'
    }

    local output
    output=$(_zsh_ai_query 'show "git" status')
    assert_equals "$?" 0
    assert_equals "$output" 'git status'
    assert_equals "$(<"$request_dir/preflight")" 'http://127.0.0.1:9000/v1/models'
    assert_equals "$(<"$request_dir/url")" "$ZSH_AI_LMSTUDIO_URL"
    local payload=$(<"$request_dir/payload")
    assert_contains "$payload" '"model": "model \"quoted\""'
    assert_contains "$payload" '"role": "system"'
    assert_contains "$payload" '"role": "user"'
    assert_contains "$payload" 'show \"git\" status'
    assert_contains "$payload" '"max_tokens": 512'
    assert_contains "$payload" '"stream": false'
    (( ! TEST_FAILED ))
)

test_check_lmstudio_failure() (
    mock_command curl '' 7
    local output
    output=$(_zsh_ai_check_lmstudio)
    assert_equals "$?" 1
    assert_contains "$output" 'LM Studio is not reachable'
    assert_contains "$output" 'full chat-completions URL'
    (( ! TEST_FAILED ))
)

test_connection_failure() (
    mock_command curl '' 7
    local output
    output=$(_zsh_ai_query_lmstudio 'show git status')
    assert_equals "$?" 1
    assert_contains "$output" 'Failed to connect to LM Studio'
    (( ! TEST_FAILED ))
)

test_preserves_json_escapes() (
    mock_jq "$1"
    mock_lmstudio '{"choices":[{"message":{"content":"printf \"%s\\n\"\t\"caf\u00e9 __ZSHAI_BS__ <think></think>\""}}]}'
    local output
    output=$(_zsh_ai_query_lmstudio 'show command')
    assert_equals "$?" 0
    assert_equals "$output" $'printf "%s\\n"\t"café __ZSHAI_BS__ <think></think>"'
    (( ! TEST_FAILED ))
)

test_api_error() (
    mock_jq "$1"
    mock_lmstudio '{"error":{"message":"Model not loaded"}}' 400
    local output
    output=$(_zsh_ai_query_lmstudio 'show date')
    assert_equals "$?" 1
    assert_contains "$output" 'LM Studio Error: Model not loaded'
    (( ! TEST_FAILED ))
)

test_empty_response() (
    mock_jq "$1"
    mock_lmstudio ''
    local output
    output=$(_zsh_ai_query_lmstudio 'show date')
    assert_equals "$?" 1
    assert_contains "$output" 'Unable to parse LM Studio response'
    (( ! TEST_FAILED ))
)

test_response() (
    mock_lmstudio "$1" "${4:-200}"
    local output
    output=$(_zsh_ai_query_lmstudio 'show git status')
    assert_equals "$?" "$2"
    assert_equals "$output" "$3"
    (( ! TEST_FAILED ))
)

echo 'Running LM Studio provider tests...'
run_test 'LM Studio config validates without an API key' test_default_config
run_test 'Dispatch checks models and sends an escaped chat payload' test_uses_models_and_chat_endpoints
run_test 'Reports an unreachable server' test_check_lmstudio_failure
run_test 'Reports a failed completion connection' test_connection_failure
run_test 'Decodes command text without alteration with jq present' test_preserves_json_escapes true
run_test 'Decodes command text without alteration without jq' test_preserves_json_escapes false
run_test 'Reports API errors with jq present' test_api_error true
run_test 'Reports API errors without jq' test_api_error false
run_test 'Rejects an empty response with jq present' test_empty_response true
run_test 'Rejects an empty response without jq' test_empty_response false
run_test 'Unwraps complete reasoning and fenced command' test_response \
    '{"choices":[{"message":{"content":"<think>reasoning</think>\nAssistant: ```zsh\ngit status\n```"}}]}' 0 'git status'
run_test 'Rejects a whitespace-only command' test_response \
    '{"choices":[{"message":{"content":"\n\n"}}]}' 1 'Error: LM Studio returned an empty command.'
run_test 'Rejects a numeric command' test_response \
    '{"choices":[{"message":{"content":123}}]}' 1 'Error: LM Studio did not return command text.'
run_test 'Rejects a completion truncated by the token limit' test_response \
    '{"choices":[{"message":{"content":"git status"},"finish_reason":"length"}]}' 1 'Error: LM Studio did not return a complete command.'
run_test 'Rejects a tool call even if content is present' test_response \
    '{"choices":[{"message":{"content":"git status","tool_calls":[{}]}}]}' 1 'Error: LM Studio did not return a complete command.'
run_test 'Rejects multiple command lines rather than truncating' test_response \
    '{"choices":[{"message":{"content":"git status\nprintf hello"}}]}' 1 'Error: LM Studio did not return a single command line.'
run_test 'Rejects incomplete reasoning rather than truncating' test_response \
    '{"choices":[{"message":{"content":"git status\n<think>unfinished"}}]}' 1 'Error: LM Studio did not return a single command line.'
run_test 'Rejects a completion body on HTTP errors' test_response \
    '{"choices":[{"message":{"content":"git status"}}]}' 1 'Error: LM Studio request failed (HTTP 503).' 503
finish_tests
