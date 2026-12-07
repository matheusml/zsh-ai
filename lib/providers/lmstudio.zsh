#!/usr/bin/env zsh

# LM Studio API provider (OpenAI-compatible chat completions)

_zsh_ai_check_lmstudio() {
    local models_url="${ZSH_AI_LMSTUDIO_URL%/*/*}/models"
    if curl --disable --noproxy '*' --proto '=http,https' -sf --max-time 5 --url "$models_url" >/dev/null 2>&1; then
        return 0
    fi
    print -r -- "Error: LM Studio is not reachable at $models_url"
    print -r -- "Load $ZSH_AI_LMSTUDIO_MODEL in LM Studio and start the local server (Developer tab, port 1234)."
    print -r -- "ZSH_AI_LMSTUDIO_URL must be the full chat-completions URL (e.g. http://127.0.0.1:1234/v1/chat/completions)."
    return 1
}

# Parse JSON the same way with or without jq. Only unwrap a complete output
# wrapper, and never turn multiple command lines into a different command.
_zsh_ai_parse_lmstudio_response() {
    perl -MJSON::PP -0777 -e '
        my ($status) = @ARGV;
        my $json = JSON::PP->new->utf8->allow_bignum;
        my $data = eval { $json->decode(scalar <STDIN>) };
        binmode STDOUT, ":encoding(UTF-8)";

        if (ref($data) eq "HASH" && ref($data->{error}) eq "HASH") {
            my $message = $data->{error}{message};
            if (defined($message) && !ref($message) && length($message)) {
                $message =~ s/[^\x20-\x7E]|%/ /g;
                print "LM Studio Error: ", substr($message, 0, 200);
                exit 1;
            }
        }
        if ($status !~ /\A2[0-9]{2}\z/) {
            print "Error: LM Studio request failed (HTTP $status).";
            exit 1;
        }
        unless (ref($data) eq "HASH" && ref($data->{choices}) eq "ARRAY"
            && ref($data->{choices}[0]) eq "HASH"
            && ref($data->{choices}[0]{message}) eq "HASH") {
            print "Error: Unable to parse LM Studio response.";
            exit 1;
        }
        my $choice = $data->{choices}[0];
        my $message = $choice->{message};
        if (defined($message->{tool_calls}) || defined($message->{function_call})
            || (defined($choice->{finish_reason}) && $choice->{finish_reason} ne "stop")) {
            print "Error: LM Studio did not return a complete command.";
            exit 1;
        }
        my $content = $message->{content};
        unless (defined($content) && !ref($content) && $json->allow_nonref->encode($content) =~ /\A"/) {
            print "Error: LM Studio did not return command text.";
            exit 1;
        }
        $content =~ s/\A[ \t\r\n]+|[ \t\r\n]+\z//g;
        $content =~ s/\A<think>.*?<\/think>[ \t\r\n]*//s;
        $content =~ s/\AAssistant:[ \t\r\n]+//;
        $content =~ s/\A```[a-zA-Z0-9_+-]*[ \t]*\r?\n(.*?)\r?\n```\z/$1/s;
        if ($content !~ /[^ \t]/ || $content eq "</think>") {
            print "Error: LM Studio returned an empty command.";
            exit 1;
        }
        if ($content =~ /[\x00-\x08\x0A-\x1F\x7F]|\A(?:```|<\/?think>)/) {
            print "Error: LM Studio did not return a single command line.";
            exit 1;
        }
        print $content;
    ' -- "$1"
}

_zsh_ai_query_lmstudio() {
    local query="$1"
    local context=$(_zsh_ai_build_context)
    local system_prompt=$(_zsh_ai_get_system_prompt "$context")
    local escaped_system_prompt=$(_zsh_ai_escape_json "$system_prompt")
    local escaped_query=$(_zsh_ai_escape_json "$query")
    local escaped_model=$(_zsh_ai_escape_json "$ZSH_AI_LMSTUDIO_MODEL")

    local max_tokens="${ZSH_AI_LMSTUDIO_MAX_TOKENS:-256}"
    [[ "$max_tokens" == <1-> && "$max_tokens" != 0* ]] || max_tokens=256

    local json_payload=$(cat <<EOF
{
    "model": "$escaped_model",
    "messages": [
        {"role": "system", "content": "$escaped_system_prompt"},
        {"role": "user", "content": "$escaped_query"}
    ],
    "max_tokens": ${max_tokens},
    "temperature": 0.3,
    "stream": false
}
EOF
)

    local response
    if ! response=$(curl --disable --noproxy '*' --proto '=http,https' -s --max-time 120 \
        --write-out $'\n%{http_code}' --header 'Content-Type: application/json' \
        --data-binary "$json_payload" --url "$ZSH_AI_LMSTUDIO_URL"); then
        print -r -- "Error: Failed to connect to LM Studio at $ZSH_AI_LMSTUDIO_URL. Is the local server running?"
        return 1
    fi

    local http_status="${response##*$'\n'}"
    if [[ "$response" != *$'\n'* || "$http_status" != [0-9][0-9][0-9] ]]; then
        print -r -- 'Error: Unable to read the LM Studio HTTP status.'
        return 1
    fi
    printf '%s' "${response%$'\n'*}" | _zsh_ai_parse_lmstudio_response "$http_status"
}
