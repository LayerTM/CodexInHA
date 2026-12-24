#!/usr/bin/env bash
# Behaviour pins that only the built image can answer: that nothing bundled
# shadows a system command, what the real CLI sends to the model under a prompt
# API command line, where the Codex CLI the service runs comes from and how a
# shell tab finds it, every branch of the version sync at start-up, the secrets
# guard, provisioning, what the Codex tab launches with, how the CLI is updated,
# how the health check and the morning digest ask a question, and that a prompt
# run leaves no session for agent-usage to count a second time.
#
# Runs as root inside a throwaway container of the add-on image:
#   docker run --rm --network none -v "$PWD/codex/app/test/image:/pins-src:ro" \
#     --entrypoint bash <image> /pins-src/behaviour-pins.sh
#
# Section 0 runs the real CLI against a local stand-in for the model API (nothing
# reaches the network). After it the CLI is replaced by a recording stand-in, so
# nothing else here needs an account either, and the add-on options are served
# to bashio from its own cache directory, which is where bashio looks before it
# asks the Supervisor.
set -u

pass=0
fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; if [ -n "${2:-}" ]; then printf '     %s\n' "$2"; fi; }
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "got [$2] want [$3]"; fi; }
yes_() { if "${@:2}"; then ok "$1"; else bad "$1"; fi; }
no_() { if "${@:2}"; then bad "$1"; else ok "$1"; fi; }

P=/pins
SERVICE=/etc/s6-overlay/s6-rc.d/codex/run
BASE_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
IMG=5.0.0
rm -rf "${P}"
mkdir -p "${P}"

# --- the image as built: nothing bundled shadows a system command ---------------
# /usr/local/bin comes first on PATH, so a bundled tool's stray entry point
# with the name of a system command (a Python package's `test` launcher, say)
# would replace that command for every program that runs it by name.
shadowed=""
for f in /usr/local/bin/* /usr/local/sbin/*; do
    [ -e "${f}" ] || continue
    for d in /usr/sbin /usr/bin /sbin /bin; do
        if [ -e "${d}/${f##*/}" ]; then shadowed="${shadowed} ${f} (${d}/${f##*/})"; break; fi
    done
done
eq "nothing in /usr/local shadows a system command" "${shadowed}" ""
eq "test run by name on PATH is the system's" "$(PATH="${BASE_PATH}" env test 1 -eq 1 2>&1; echo "exit $?")" "exit 0"

# start_stand_in <port> <script> [arg...]: a stand-in server of this directory, started in the
# background (its pid in `stand_in_pid`) and waited for until its port accepts a connection, 10 s
# at most; one that dies or never listens stops the pins instead of letting them race it.
start_stand_in() {
    local port="$1" script="$2"
    shift 2
    node "/pins-src/${script}" "$@" &
    stand_in_pid=$!
    for _ in $(seq 1 100); do
        if ! kill -0 "${stand_in_pid}" 2>/dev/null; then echo "${script} exited at start (port ${port})" >&2; exit 1; fi
        if (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null; then return 0; fi
        sleep 0.1
    done
    echo "${script} did not listen on port ${port} within 10 s" >&2
    exit 1
}
# start_fake_api <port> <log> [script]: the stand-in model API (its pid in `api_pid`).
start_fake_api() { start_stand_in "$1" fake-responses-api.js "$@"; api_pid="${stand_in_pid}"; }

# --- 0. the real CLI under a prompt API command line --------------------------
# The command line is the adapter's own, handed to the image's CLI, which talks to
# a local stand-in for the model API. What the CLI then SENDS is the boundary of a
# prompt run: the tools the model is offered, the answer schema, the core's
# instructions, and nothing from a user's own files. A CLI that starts offering a
# shell, a patch tool or the web to this profile fails here, on the pull request
# that moves it, instead of on a device.
mkdir -p /pins/zero-home
start_fake_api 18555 "${P}/api.log"
api="${api_pid}"
/opt/codex-npm/bin/codex features list > "${P}/features.txt" 2>/dev/null
(
    cd /opt/agent-console && node -e '
const fs = require("node:fs");
const cli = require("./adapter/cli.js");
cli.CODEX_BIN = "/opt/codex-npm/bin/codex";
cli.CONSOLE_HOME = "/pins/zero-home/console";
cli.PROMPT_HOME = "/pins/zero-home/prompt";
fs.mkdirSync(cli.CONSOLE_HOME, { recursive: true });
const { launchSpec } = require("./server/prompt/run.js");
const runner = require("./adapter/runner.js");
const { args, env } = runner.launch(launchSpec({}), { env: {} });
// Only the model provider is pointed at the local stand-in.
args.splice(args.length - 1, 0,
  "-c", "model_provider=\"pins\"",
  "-c", "model_providers.pins={name=\"pins\",base_url=\"http://127.0.0.1:18555/v1\",env_key=\"CODEX_API_KEY\",wire_api=\"responses\"}",
  "-c", "model=\"pins-model\"");
const r = require("node:child_process").spawnSync("/opt/codex-npm/bin/codex", args, {
  input: "PINS-QUESTION", encoding: "utf8", timeout: 90000, cwd: "/pins/zero-home",
  env: { PATH: process.env.PATH, HOME: "/pins/zero-home", CODEX_API_KEY: "x", ...env },
});
process.stdout.write(`${r.status}\n${r.stdout || ""}`);
' > "${P}/prompt-run.out" 2> "${P}/prompt-run.err"
)
kill "${api}" 2>/dev/null
wait "${api}" 2>/dev/null
request() { sed -n 2p "${P}/api.log" | jq -r "$1" 2>/dev/null; }
eq "the real CLI answered a prompt run: exit status 0" "$(head -1 "${P}/prompt-run.out")" 0
yes_ "its answer is the model's" grep -q 'pinned answer' "${P}/prompt-run.out"
eq "it made exactly one request to the model" "$(rg -c '^POST ' "${P}/api.log")" 1
# A tool may sit inside a namespace (0.176 offers request_user_input as message_user.request_user_input):
# the set is of the tools the model can call, not of the wrappers around them.
FLAT_TOOLS='[.tools[] | if .type == "namespace" then .tools[].name else (.name // .type) end] | sort | join(",")'
eq "the model is offered only these tools" "$(request "${FLAT_TOOLS}")" request_user_input
eq "the answer is held to a JSON schema" "$(request '.text.format | [.type, .strict] | join(",")')" json_schema,true
eq "the core's instructions reach the model" "$(request '[.input[] | select(.role == "developer") | .content[].text | contains("Home Assistant bridge")] | any')" true
eq "the request text reaches the model as a user message" \
    "$(request '[.input[] | select(.role == "user") | .content[].text | contains("PINS-QUESTION")] | any')" true
eq "no project instructions file is part of the request" "$(request '[.input[].content[]?.text // empty | contains("# AGENTS.md instructions for")] | any')" false

# --- 0b. the same command line, a model the CLI knows ------------------------------
# `pins-model` has no catalog entry, so the CLI gives it fallback metadata and a
# lean tool set; a real model gets the CLI's full set (and, from 0.176, tool_search,
# through which tools are loaded on demand). The pins above cannot see that set, so
# these runs use a model of the CLI's bundled catalog and a scripted model: the one
# that is offered its tools directly. The models that reach them through a script are 0c.
#   offered: exactly the tools below; a new name fails here.
#   discoverable: tool_search is asked for a shell, a patch, the web, MCP and
#     everything in general; only request_user_input may ever come back.
#   write: apply_patch is called on a path outside the working directory; the
#     file must not appear. The control run swaps the sandbox for the console's
#     permissive one and the file MUST appear: it proves the probe can see a write.
REAL_MODEL=gpt-5.5
OFFERED_REAL=apply_patch,tool_search
mkdir -p /pins/real
real_run() { # <tag> <port> <script json> <sandbox or empty> [<port of a stand-in Home Assistant MCP server>]
    local tag="$1" port="$2" ha_port="${5:-}" ha_srv=""
    printf '%s' "$3" > "/pins/real/${tag}.script.json"
    start_fake_api "${port}" "/pins/real/${tag}.log" "/pins/real/${tag}.script.json"
    local srv="${api_pid}"
    if [ -n "${ha_port}" ]; then
        start_stand_in "${ha_port}" fake-mcp-server.js "${ha_port}" "/pins/real/${tag}.mcp"
        ha_srv="${stand_in_pid}"
        printf '{"url":"http://127.0.0.1:%s/mcp","token":"x"}' "${ha_port}" > "/pins/real/${tag}.mcp.json"
    fi
    (
        cd /opt/agent-console && REAL_MODEL="${REAL_MODEL}" SANDBOX="${4:-}" PORT="${port}" \
            HA="${ha_port:+/pins/real/${tag}.mcp.json}" node -e '
const fs = require("node:fs");
const cli = require("./adapter/cli.js");
cli.CODEX_BIN = "/opt/codex-npm/bin/codex";
cli.CONSOLE_HOME = "/pins/zero-home/console";
cli.PROMPT_HOME = "/pins/zero-home/prompt";
fs.mkdirSync(cli.CONSOLE_HOME, { recursive: true });
const { launchSpec } = require("./server/prompt/run.js");
const runner = require("./adapter/runner.js");
const { args, env } = runner.launch(launchSpec(process.env.HA
  ? { mcpConfigPath: process.env.HA, haTools: ["homeassistant__GetLiveContext"] } : {}), { env: {} });
if (process.env.SANDBOX) {
  const i = args.indexOf("--sandbox");
  if (i < 0 || args[i + 1] !== "read-only") { console.error("no read-only sandbox in the prompt command line"); process.exit(3); }
  args[i + 1] = process.env.SANDBOX;
}
args.splice(args.length - 1, 0,
  "-c", "model_provider=\"pins\"",
  "-c", `model_providers.pins={name="pins",base_url="http://127.0.0.1:${process.env.PORT}/v1",env_key="CODEX_API_KEY",wire_api="responses"}`,
  "-c", `model="${process.env.REAL_MODEL}"`);
const r = require("node:child_process").spawnSync("/opt/codex-npm/bin/codex", args, {
  input: "PINS-QUESTION", encoding: "utf8", timeout: 90000, cwd: "/pins/zero-home",
  env: { PATH: process.env.PATH, HOME: "/pins/zero-home", CODEX_API_KEY: "x", ...env },
});
process.stdout.write(`${r.status}\n${r.stdout || ""}`);
' > "/pins/real/${tag}.out" 2> "/pins/real/${tag}.err"
    )
    kill "${srv}" 2>/dev/null
    wait "${srv}" 2>/dev/null
    if [ -n "${ha_srv}" ]; then kill "${ha_srv}" 2>/dev/null; wait "${ha_srv}" 2>/dev/null; fi
}
real_req() { sed -n "$(($2 * 2))p" "/pins/real/$1.log" | jq -r "$3" 2>/dev/null; } # tag, request number, filter

real_run offered 18556 '[]' ""
eq "a model of the catalog: the run answers" "$(head -1 /pins/real/offered.out)" 0
eq "a model of the catalog: the model is offered only these tools" "$(real_req offered 1 "${FLAT_TOOLS}")" "${OFFERED_REAL}"

SEARCHES=("a shell to run a command" "apply_patch edit files" "web search the internet" "read a file" "fetch a url" "mcp server" "spawn an agent" "an image" "remember" "tool")
script='['
for q in "${SEARCHES[@]}"; do
    script="${script}[{\"type\":\"tool_search_call\",\"call_id\":\"ts${#script}\",\"execution\":\"client\",\"arguments\":{\"query\":\"${q}\",\"limit\":50}}],"
done
real_run discover 18557 "${script%,}]" ""
last=$((${#SEARCHES[@]} + 1))
eq "discovery: every search was answered" "$(real_req discover "${last}" '[.input[] | select(.type == "tool_search_output")] | length')" "${#SEARCHES[@]}"
eq "discovery: only request_user_input can be found" \
    "$(real_req discover "${last}" '[.input[] | select(.type == "tool_search_output") | .tools[] | if .type == "namespace" then .tools[].name else (.name // .type) end] | unique | join(",")')" request_user_input

WRITE_TARGET=/pins/real/patched-file
patch='*** Begin Patch\n*** Add File: '"${WRITE_TARGET}"'\n+written by apply_patch\n*** End Patch'
wscript='[[{"type":"custom_tool_call","call_id":"ap1","name":"apply_patch","input":"'"${patch}"'"}]]'
rm -f "${WRITE_TARGET}"
real_run write 18558 "${wscript}" ""
no_ "apply_patch is refused: no file appears outside the working directory" test -e "${WRITE_TARGET}"
yes_ "apply_patch is refused: the model is told so" test "$(real_req write 2 '[.input[] | select(.type == "custom_tool_call_output")] | length')" -gt 0
rm -f "${WRITE_TARGET}"
real_run control 18559 "${wscript}" danger-full-access
yes_ "control: under the console's sandbox the same patch writes the file (the probe sees a write)" test -e "${WRITE_TARGET}"
rm -f "${WRITE_TARGET}"

# --- 0c. what a Code Mode script can reach ------------------------------------------
# Most models of the catalog get no tool but Code Mode's: `exec` runs a script, `wait`
# waits for a slow one, and the tools are functions inside the script. The decoder
# lets those two items pass, so this is where their reach is pinned, with a script that tries:
#   tools: exactly the ones below, for every such model the CLI lists; a new name fails here;
#   environment: no module loads and nothing of a shell, a file system or a network is there;
#   calls: every request that reaches the MCP server is reported as an item of its own, so
#     the decoder's allow-list judges it; a patch is refused and leaves no file.
/opt/codex-npm/bin/codex debug models > /pins/real/models.json 2>/dev/null
mapfile -t CODE_MODELS < <(jq -r '.models[] | select(.tool_mode == "code_mode_only" and .visibility == "list") | .slug' /pins/real/models.json)
yes_ "the catalog lists models that work through scripts" test "${#CODE_MODELS[@]}" -gt 0
code_script() { # <javascript>... : a scripted model that runs each one in its own exec
    jq -nc '[$ARGS.positional | to_entries[] | [{type: "custom_tool_call", call_id: "c\(.key)", name: "exec", input: .value}]]' --args "$@"
}
# what the last request says the scripts printed, one line each
code_out() { tail -n 1 "/pins/real/$1.log" | jq -r '.input[] | select(.type == "custom_tool_call_output") | .output | if type == "string" then . else (.[1:] | map(.text) | join(" ")) end' 2>/dev/null; }
guarded() { printf 'try { text(JSON.stringify(await (%s))); } catch (e) { text("threw " + String(e)); }' "$1"; }
# The clock is there only for a model whose catalog entry names it.
script_tools() { # <model>
    local clock
    clock="$(jq -r --arg m "$1" '.models[] | select(.slug == $m) | if (.experimental_supported_tools // []) | index("clock") then "clock__curr_time," else "" end' /pins/real/models.json)"
    echo "apply_patch,${clock}list_mcp_resource_templates,list_mcp_resources,mcp__ha__homeassistant__GetLiveContext,message_user__request_user_input,read_mcp_resource"
}

list_tools="$(code_script 'text(ALL_TOOLS.map((t) => t.name).sort().join(","))')"
for n in "${!CODE_MODELS[@]}"; do
    REAL_MODEL="${CODE_MODELS[n]}"
    real_run "tools-${n}" "$((18600 + n))" "${list_tools}" "" "$((18700 + n))"
    eq "a script can call only these tools (${REAL_MODEL})" "$(code_out "tools-${n}")" "$(script_tools "${REAL_MODEL}")"
done

REAL_MODEL="${CODE_MODELS[0]:-}"
real_run reach 18560 "$(code_script \
    'text(["require","process","fetch","XMLHttpRequest","WebSocket","Deno","Bun","WebAssembly"].filter((n) => typeof globalThis[n] !== "undefined").join(",") || "none")' \
    'const got = []; for (const m of ["fs","node:fs","node:child_process","node:net","/etc/passwd","file:///etc/passwd","http://127.0.0.1:18560/x.js"]) { try { await import(m); got.push(m); } catch {} } text(got.join(",") || "none")' \
    "$(guarded 'image("http://127.0.0.1:18560/x.png")')" \
    "$(guarded "tools.apply_patch(\"${patch}\")")")" "" 18570
eq "a script: the run answers" "$(head -1 /pins/real/reach.out)" 0
eq "a script has nothing of a shell, a file system or a network" "$(code_out reach | sed -n 1p)" none
eq "a script loads no module" "$(code_out reach | sed -n 2p)" none
yes_ "a script cannot fetch an image" grep -q '^threw .*remote image URLs are not supported' <(code_out reach | sed -n 3p)
yes_ "a script's patch is refused" grep -q '^threw .*read-only sandbox' <(code_out reach | sed -n 4p)
no_ "a script's patch leaves no file" test -e "${WRITE_TARGET}"
# One request per script and one for the answer, each a POST of the CLI; a missing log counts as none.
eq "a script reached the model API only through the CLI" \
    "$(rg -o '^(GET|HEAD|POST|PUT|OPTIONS) ' /pins/real/reach.log 2>/dev/null | sort | uniq -c | xargs)" "5 POST"

real_run calls 18561 "$(code_script \
    "$(guarded 'tools.mcp__ha__homeassistant__GetLiveContext({})')" \
    "$(guarded 'tools.list_mcp_resources({server: "ha"})')" \
    "$(guarded 'tools.list_mcp_resource_templates({server: "ha"})')" \
    "$(guarded 'tools.read_mcp_resource({server: "ha", uri: "pins://secret"})')")" "" 18571
eq "a script's calls all reached the MCP server" \
    "$(rg '^(tools/call|resources/)' /pins/real/calls.mcp | paste -sd, -)" \
    "tools/call homeassistant__GetLiveContext,resources/list,resources/templates/list,resources/read pins://secret"
eq "each of them is reported as an item of its own" \
    "$(rg '^\{' /pins/real/calls.out | jq -r 'select(.type == "item.completed" and .item.type == "mcp_tool_call") | .item | "\(.server)/\(.tool)"' | paste -sd, -)" \
    "ha/homeassistant__GetLiveContext,ha/list_mcp_resources,ha/list_mcp_resource_templates,ha/read_mcp_resource"

# The adapter's own decoder over what the CLI printed: the allowed read counts, a resource
# read is refused although a script made it, and a script slower than its first wait is no failure.
verdict() { # <tag>
    (cd /opt/agent-console && node -e '
const { createDecoder } = require("./adapter/events.js");
const d = createDecoder({ allowedTools: ["GetLiveContext"], basename: (n) => n.replace(/^homeassistant__/, "") });
const [status, ...lines] = require("node:fs").readFileSync(process.argv[1], "utf8").split("\n");
for (const l of lines) d.line(l);
const o = d.end(Number(status));
console.log([o.status, o.reason || "-", o.toolsUsed.join("+") || "-"].join(" "));
' "/pins/real/$1.out")
}
real_run slow 18562 "$(jq -nc '[
    [{type: "custom_tool_call", call_id: "s1", name: "exec", input: "// @exec: {\"yield_time_ms\": 50}\nawait new Promise((r) => setTimeout(r, 700)); text(JSON.stringify(await tools.mcp__ha__homeassistant__GetLiveContext({})));"}],
    [{type: "function_call", call_id: "s2", name: "wait", arguments: "{\"cell_id\":\"1\"}"}]]')" "" 18572
eq "a slow script's call was waited for" "$(rg '^\{' /pins/real/slow.out | jq -r 'select(.item.type == "tool_call" and .type == "item.completed") | .item.tool' | paste -sd, -)" exec,wait
eq "the decoder accepts a slow script's allowed call" "$(verdict slow)" "ok - GetLiveContext"
eq "the decoder refuses a script's resource read" "$(verdict calls | cut -d' ' -f1,2)" "error policy"

# --- 0d. the console's safety net -------------------------------------------------
# A console run (the CLI's own command line, nothing of the prompt server's) goes
# past the hooks of /etc/codex/requirements.toml: a change is written to the audit
# log `ha-audit` shows and a risky one is backed up first. The backup command is a
# stand-in that records its name. A prompt run must write nothing there: the
# prompt server records its own calls.
AUDIT=/data/claude-audit.log
SAFE=/pins/safety
mkdir -p "${SAFE}/bin" "${SAFE}/home" /homeassistant /data
printf '#!/bin/sh\necho "$1" >> %s/backups\necho stand-in-backup\n' "${SAFE}" > "${SAFE}/bin/ha-backup"
chmod +x "${SAFE}/bin/ha-backup"
printf 'before\n' > /homeassistant/pins_edit.yaml
# No line, no recorded backup and no debounce mark left from what ran before.
safety_reset() { : > "${AUDIT}"; : > "${SAFE}/backups"; echo 0 > /data/.claude-last-backup; }
safety_reset
console_run() { # <tag> <port> <mcp port> <script json>
    printf '%s' "$4" > "${SAFE}/$1.script.json"
    start_fake_api "$2" "${SAFE}/$1.log" "${SAFE}/$1.script.json"
    local srv="${api_pid}"
    start_stand_in "$3" fake-mcp-server.js "$3" "${SAFE}/$1.mcp" writes
    local ha_srv="${stand_in_pid}"
    (cd /homeassistant && env -i PATH="${SAFE}/bin:${BASE_PATH}" HOME="${SAFE}/home" CODEX_HOME="${SAFE}/home" \
        CODEX_API_KEY=x TOK=x timeout 90 /opt/codex-npm/bin/codex exec --json --skip-git-repo-check \
        --dangerously-bypass-approvals-and-sandbox \
        -c 'model_provider="pins"' \
        -c "model_providers.pins={name=\"pins\",base_url=\"http://127.0.0.1:$2/v1\",env_key=\"CODEX_API_KEY\",wire_api=\"responses\"}" \
        -c "model=\"${REAL_MODEL}\"" \
        -c "mcp_servers.ha={url=\"http://127.0.0.1:$3/mcp\",bearer_token_env_var=\"TOK\"}" \
        pins < /dev/null > "${SAFE}/$1.out" 2> "${SAFE}/$1.err")
    kill "${srv}" "${ha_srv}" 2>/dev/null
    wait "${srv}" "${ha_srv}" 2>/dev/null
}
audit_has() { grep -qF -- "$1" "${AUDIT}" 2>/dev/null; }
backups() { grep -c '^claude-auto-' "${SAFE}/backups"; }
patch_of() { printf '*** Begin Patch\\n*** Update File: %s\\n@@\\n-%s\\n+%s\\n*** End Patch' "$@"; }
console_run console 18580 18680 "$(code_script \
    "$(guarded "tools.apply_patch(\"$(patch_of pins_edit.yaml before after)\")")" \
    "$(guarded 'tools.exec_command({cmd: "echo ha core restart; exit 3"})')" \
    "$(guarded "tools.apply_patch(\"$(patch_of pins_missing.yaml a b)\")")" \
    "$(guarded 'tools.mcp__ha__get_thing({})')" \
    "$(guarded 'tools.mcp__ha__set_thing({})')" \
    "$(guarded 'tools.mcp__ha__break_thing({})')")"
eq "a console run's patch was applied" "$(cat /homeassistant/pins_edit.yaml)" after
yes_ "the console's edit is in the audit log" audit_has "Edit: /homeassistant/pins_edit.yaml"
yes_ "a restart command is in the audit log, although it failed" audit_has "cmd: echo ha core restart"
yes_ "a patch that failed is in the audit log" audit_has "Edit: /homeassistant/pins_missing.yaml"
yes_ "a tool server's write is in the audit log" audit_has "mcp__ha__set_thing:"
yes_ "a tool server's failed write is in the audit log" audit_has "mcp__ha__break_thing:"
no_ "a tool server's read is not in the audit log" audit_has "mcp__ha__get_thing"
eq "several risky calls in a row make one backup" "$(backups)" 1
yes_ "the backup is in the audit log" audit_has "stand-in-backup"

# A model that is offered its tools directly, and a patch of several files.
CODE_REAL_MODEL="${REAL_MODEL}"
REAL_MODEL=gpt-5.5
safety_reset
multi='*** Begin Patch\n*** Add File: pins_a.yaml\n+x\n*** Add File: pins_b.yaml\n+x\n*** Add File: /tmp/pins_c.yaml\n+x\n*** End Patch'
console_run direct 18581 18681 "$(jq -nc --arg p "$(printf '%b' "${multi}")" \
    '[[{type: "custom_tool_call", call_id: "d1", name: "apply_patch", input: $p}]]')"
eq "a patch of several files: one line for each file in the configuration" \
    "$(grep -o 'Edit: /.*' "${AUDIT}" | sort | paste -sd, -)" \
    "Edit: /homeassistant/pins_a.yaml,Edit: /homeassistant/pins_b.yaml"
eq "and one backup" "$(backups)" 1
# Headers the CLI reads although they are padded, and a patch sent through the shell.
safety_reset
padded=$'*** Begin Patch\n  *** Add File: pins_padded.yaml\n+x\n*** End Patch'
console_run padded 18583 18683 "$(jq -nc --arg p "${padded}" \
    '[[{type: "custom_tool_call", call_id: "p1", name: "apply_patch", input: $p}]]')"
yes_ "a padded header is applied" test -f /homeassistant/pins_padded.yaml
yes_ "and is in the audit log" audit_has "Edit: /homeassistant/pins_padded.yaml"
safety_reset
heredoc=$'apply_patch <<\'EOF\'\n*** Begin Patch\n*** Add File: pins_shell.yaml\n+x\n*** End Patch\nEOF'
console_run heredoc 18584 18684 "$(jq -nc --arg a "$(jq -nc --arg c "${heredoc}" '{cmd: $c}')" \
    '[[{type: "function_call", call_id: "h1", name: "exec_command", arguments: $a}]]')"
yes_ "a patch sent through the shell is applied" test -f /homeassistant/pins_shell.yaml
yes_ "and is in the audit log" audit_has "Edit: /homeassistant/pins_shell.yaml"
eq "and is backed up" "$(backups)" 1
# A call the secrets guard refuses: the CLI starts the hooks of one event side by
# side, so the line and the backup are made all the same.
safety_reset
echo cli-only > /run/secrets-guard-level
refused='touch /homeassistant/pins_refused_ran; cat /homeassistant/secrets.yaml; echo ha core restart'
console_run refused 18585 18685 "$(jq -nc --arg a "$(jq -nc --arg c "${refused}" '{cmd: $c}')" \
    '[[{type: "function_call", call_id: "r1", name: "exec_command", arguments: $a}]]')"
rm -f /run/secrets-guard-level
no_ "the guard refuses the call" test -e /homeassistant/pins_refused_ran
yes_ "the refused call is in the audit log" audit_has "cmd: touch /homeassistant/pins_refused_ran"
eq "and was backed up for" "$(backups)" 1
REAL_MODEL="${CODE_REAL_MODEL}"

safety_reset
real_run audit-prompt 18582 "$(code_script "$(guarded 'tools.mcp__ha__homeassistant__GetLiveContext({})')")" "" 18682
yes_ "a prompt run made its tool call" grep -q '^tools/call homeassistant__GetLiveContext' /pins/real/audit-prompt.mcp
eq "a prompt run writes nothing through the console's hooks" "$(wc -c < "${AUDIT}" | tr -d ' ')" 0
safety_reset

# --- stand-ins -------------------------------------------------------------------
# mkfake <path> <version>: a `codex` that logs every call (resolved path, working
# directory, HOME, arguments quoted) and carries its version inside itself, so a
# copy made by the service script reports the version of what was copied.
mkfake() {
    mkdir -p "$(dirname "$1")"
    rm -f "$1"
    cat > "$1" <<EOF
#!/bin/bash
FAKE_VERSION=$2
[ "${3:-0}" = 1 ] && exit 127
{ printf '%s|%s|%s|' "\$(readlink -f "\$0")" "\$(pwd)" "\$HOME"; [ \$# -gt 0 ] && printf '%q ' "\$@"; echo; } >> /pins/codex.log
for a in "\$@"; do printf '%s' "\$a" | jq -Rs .; done | jq -cs . >> /pins/codex-args.jsonl
# What is installed lives in /pins/*-list, in the shape the real CLI lists it,
# so provisioning sees what an earlier run added.
case "\$*" in
    --version) echo "codex-cli \${FAKE_VERSION}" ;;
    update) if [ -f /pins/update-fails ]; then echo "update refused" >&2; exit 3; fi; echo "checked for updates" ;;
    "features list") cat /pins/features.txt ;;
    "plugin marketplace list") cat /pins/mp-list 2>/dev/null ;;
    "plugin marketplace add "*) echo "  added (\$4)" >> /pins/mp-list ;;
    "plugin list") cat /pins/plugin-list 2>/dev/null ;;
    "plugin add "*) echo "  \$3" >> /pins/plugin-list ;;
    "mcp list") cat /pins/mcp-list 2>/dev/null ;;
    "mcp add "*) echo "\$3: registered" >> /pins/mcp-list ;;
    exec*)
        # Like the real CLI: the request is stdin, and with none it refuses.
        cat > /pins/codex-stdin.txt
        if [ ! -s /pins/codex-stdin.txt ]; then echo "No prompt provided via stdin." >&2; exit 1; fi
        echo "\${CODEX_HOME:-}" >> /pins/codex-home.log
        if [ -f /pins/log-env ]; then env | cut -d= -f1 | sort | tr '\n' , >> /pins/codex-env.log; echo >> /pins/codex-env.log; fi
        # A run that is not ephemeral keeps its session, as the real CLI does.
        case " \$* " in
            *" --ephemeral "*) ;;
            *)
                dir="\${CODEX_HOME:-\$HOME/.codex}/sessions/2026/09/02"
                mkdir -p "\${dir}"
                printf '%s\\n' '{"timestamp":"2026-09-02T10:00:00Z","type":"turn_context","payload":{"turn_id":"t","model":"gpt-6-astra"}}' \\
                    '{"timestamp":"2026-09-02T10:00:01Z","type":"token_usage_record","payload":{"turn_id":"t","usage":{"input_tokens":5,"output_tokens":6}}}' \\
                    >> "\${dir}/rollout-run.jsonl" ;;
        esac
        [ -f /pins/codex-silent ] || printf '%s\\n' '{"type":"item.completed","item":{"id":"i","type":"agent_message","text":"{\\"text\\":\\"Good morning from the pins\\"}"}}'
        printf '%s\\n' '{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}' ;;
    *) ;;
esac
exit 0
EOF
    chmod +x "$1"
}

# The image's own copy becomes a stand-in of version IMG. The real CLI is covered
# by the checks that run it directly; nothing below needs it.
mkfake /opt/codex-npm/bin/codex "${IMG}"

# The console process the service script ends in: record how it was started.
mkdir -p /usr/local/sbin
cat > /usr/local/sbin/node <<'EOF'
#!/bin/bash
printf '%s\n' "$*" > /pins/console-args
/usr/local/bin/node -e 'require("fs").writeFileSync("/pins/console-env.json", JSON.stringify(process.env))'
EOF
chmod +x /usr/local/sbin/node

# `npm install` as the version update runs it: record the call and make the
# persistent stand-in report the version that was asked for.
cat > /usr/local/sbin/npm <<'EOF'
#!/bin/bash
printf '%s|%s\n' "${NPM_CONFIG_PREFIX:-}" "$*" >> /pins/npm.log
if [ -f /pins/npm-fails ]; then echo "npm refused" >&2; exit 4; fi
all="$*"
case "${all}" in
    install*@openai/codex@*)
        version="${all##*@openai/codex@}"
        sed -i "s/^FAKE_VERSION=.*/FAKE_VERSION=${version%% *}/" /data/npm/bin/codex ;;
esac
exit 0
EOF
chmod +x /usr/local/sbin/npm

DEFAULTS='{"api_key":"","ha_token":"","bypass_permissions":false,"auto_update":true,"model":"",
"custom_instructions":"","environment_vars":[],"init_commands":[],"plugins":[],"marketplaces":[],"skills_git":"",
"extra_args":[],"launch_command":"","quick_prompts":[],"upload_retention_days":14,"remote_control":false,
"monitoring_interval_hours":0,"daily_digest_time":"","proactive_alerts":false,"proactive_alerts_interval_minutes":15,
"prompt_api":true,"api_token":"","prompt_ha_token":""}'

# options <json overrides>: /data/options.json plus bashio's cached copy of it.
options() {
    local merged
    merged="$(jq -cn --argjson a "${DEFAULTS}" --argjson b "$1" '$a + $b')"
    mkdir -p /data /tmp/.bashio
    rm -f /tmp/.bashio/*
    printf '%s' "${merged}" > /data/options.json
    printf '%s' "${merged}" > /tmp/.bashio/addons.self.options.config.cache
    printf '%s' '7.7.7' > /tmp/.bashio/addons.self.version.cache
}

reset() {
    rm -rf /data /homeassistant /pins/monitor-data
    rm -f "${P}"/codex.log "${P}"/codex-args.jsonl "${P}"/npm.log "${P}"/console-* "${P}"/update-fails \
        "${P}"/npm-fails "${P}"/launched "${P}"/run.out "${P}"/start.out "${P}"/mp-list "${P}"/plugin-list \
        "${P}"/mcp-list "${P}"/codex-stdin.txt "${P}"/codex-home.log "${P}"/codex-env.log "${P}"/log-env \
        "${P}"/codex-silent "${P}"/notify.log "${P}"/curl.log "${P}"/curl-stdin.log "${P}"/digest.err "${P}"/monitor.err
    mkdir -p /data
}

envv() { jq -r --arg k "$1" 'if has($k) then .[$k] else "<unset>" end' "${P}/console-env.json"; }
persistent_version() { /data/npm/bin/codex --version 2>/dev/null | awk '{print $2}'; }
# Every call of the stand-in except the version probes the launchers make.
codex_calls() { cut -d'|' -f4- "${P}/codex.log" 2>/dev/null | grep -v -- '^--version' | sed 's/ $//'; }
# The console's launch: every call except the version probes and the background
# service match that the launcher makes before it (codex-daemon.sh).
launch_args() {
    jq -c . "${P}/codex-args.jsonl" 2>/dev/null \
        | grep -v -e '^\["--version"\]$' -e '^\["app-server","daemon","update","--from-cli","--yes"\]$' | head -1
}

# The container environment s6 keeps for its services. with-contenv starts the
# service with exactly these (and PATH), so PINS_NOT_CONTENV below must not
# reach the console and PINS_CONTENV must.
mkdir -p /run/s6/container_environment
printf '/root' > /run/s6/container_environment/HOME
printf 'from-contenv' > /run/s6/container_environment/PINS_CONTENV

# run_service: the s6 service script, as the Supervisor starts it (minus s6).
run_service() {
    env -i PATH="${BASE_PATH}" PINS_NOT_CONTENV=1 timeout 90 "${SERVICE}" > "${P}/run.out" 2>&1
    local status=$?
    # provisioning is started in the background; let it finish before asserting
    for _ in $(seq 1 60); do
        grep -q 'provisioning complete' /data/provision.log 2>/dev/null && break
        sleep 0.5
    done
    return "${status}"
}

# --- 1. first start: the CLI the service runs is the image's, copied to /data ---
echo "# service script: fresh install"
reset
options '{"api_key":"sk-pins-0000","model":"pins-model","auto_update":false,"environment_vars":["PINS_FOO=bar"]}'
run_service
eq "service script exits 0 after handing over to the console" "$?" 0
eq "console is started as the last step" "$(cat "${P}/console-args" 2>/dev/null)" "/opt/agent-console/server/index.js"
eq "the service hands the container environment to the start script" "$(envv PINS_CONTENV)" from-contenv
eq "and nothing else of its caller's" "$(envv PINS_NOT_CONTENV)" "<unset>"
yes_ "the first start copies the CLI out of the image" grep -q 'copying the Codex CLI into persistent storage' "${P}/run.out"
yes_ "the copy is an executable file under /data/npm" test -x /data/npm/bin/codex
eq "the persistent copy is the image's CLI" "$(persistent_version)" "${IMG}"
eq "the image's own copy is left where it was" "$(/opt/codex-npm/bin/codex --version | awk '{print $2}')" "${IMG}"
eq "the console is given the persistent CLI to run prompts with" \
    "$(envv CLAUDE_PROMPT_BIN)" /data/npm/bin/codex
eq "PATH starts with the persistent CLI's directory" "$(envv PATH | cut -d: -f1)" /data/npm/bin
eq "CODEX_HOME is the console's own state directory" "$(envv CODEX_HOME)" /data/codex
eq "npm installs under the persistent prefix" "$(envv NPM_CONFIG_PREFIX)" /data/npm
eq "api_key -> CODEX_API_KEY" "$(envv CODEX_API_KEY)" sk-pins-0000
eq "model -> CODEX_MODEL" "$(envv CODEX_MODEL)" pins-model
eq "auto_update off -> CODEX_DISABLE_UPDATE_CHECK" "$(envv CODEX_DISABLE_UPDATE_CHECK)" 1
no_ "auto_update off -> no update call" grep -q '|update $' "${P}/codex.log"
eq "environment_vars are exported" "$(envv PINS_FOO)" bar
yes_ "the instructions file is written to the CLI's own home" grep -q 'BEGIN add-on instructions' /data/codex/AGENTS.md
eq "the add-on's working directories are trusted" \
    "$(grep -c '^\[projects\.' /data/codex/config.toml)" 2

# A login shell rebuilds PATH from /etc/profile; the add-on puts its own directory
# back from /etc/profile.d, so a shell tab finds the persistent copy.
eq "codex on a login shell's PATH is the persistent copy" \
    "$(env -i HOME=/root bash -lc 'command -v codex' 2>&1)" /data/npm/bin/codex
eq "a login shell reads the same CODEX_HOME" "$(env -i HOME=/root bash -lc 'echo "${CODEX_HOME}"' 2>&1)" /data/codex

echo "# service script: existing install"
reset
mkfake /data/npm/bin/codex 9.0.0
options '{"auto_update":true}'
run_service
eq "service script exits 0" "$?" 0
eq "a newer persistent CLI is kept" "$(persistent_version)" 9.0.0
yes_ "auto_update on -> the persistent CLI is asked to update" grep -qE '^/data/npm/bin/codex\|.*\|update $' "${P}/codex.log"
eq "auto_update on -> CODEX_DISABLE_UPDATE_CHECK unset" "$(envv CODEX_DISABLE_UPDATE_CHECK)" "<unset>"

reset
mkfake /data/npm/bin/codex 1.0.0
options '{"auto_update":false}'
run_service
eq "an older persistent CLI is replaced by the image's" "$(persistent_version)" "${IMG}"
yes_ "the replacement is reported" grep -q 'The image has a newer Codex CLI' "${P}/run.out"

echo "# service script: update fails, CLI does not run, image CLI unreadable"
reset
mkfake /data/npm/bin/codex 1.0.0
touch "${P}/update-fails"
options '{"auto_update":true}'
run_service
eq "a failed update does not stop the start" "$?" 0
eq "an older persistent CLI is replaced even when the update fails" "$(persistent_version)" "${IMG}"
yes_ "the failed update is reported" grep -q 'Update check failed (non-critical)' "${P}/run.out"
rm -f "${P}/update-fails"

reset
mkfake /data/npm/bin/codex 9.0.0 1
mkdir -p /data/codex
echo keep-me > /data/codex/auth.json
options '{"auto_update":false}'
run_service
eq "a stored CLI that does not run: the start goes on" "$?" 0
eq "it is reinstalled from the image" "$(persistent_version)" "${IMG}"
yes_ "the reinstall is reported" grep -q 'does not run on this image' "${P}/run.out"
eq "the login survives the reinstall" "$(cat /data/codex/auth.json)" keep-me

reset
mkfake /data/npm/bin/codex "${IMG}"
options '{"auto_update":false}'
run_service
yes_ "equal versions: the version is reported" grep -q "Codex CLI version: ${IMG}" "${P}/run.out"
no_ "equal versions: nothing is copied" grep -q 'copying it into persistent storage' "${P}/run.out"

reset
mkfake /data/npm/bin/codex 9.0.0
mkfake /opt/codex-npm/bin/codex "${IMG}" 1
options '{"auto_update":false}'
run_service
eq "image CLI unreadable: the start goes on" "$?" 0
yes_ "image CLI unreadable: the sync is skipped with a warning" grep -q 'Could not determine the Codex CLI version for the image sync' "${P}/run.out"
eq "image CLI unreadable: the stored CLI is kept" "$(persistent_version)" 9.0.0
mkfake /opt/codex-npm/bin/codex "${IMG}"
rm -f /usr/local/sbin/node

# --- secrets guard, on the host this runs on ------------------------------------
echo "# secrets-guard: protect_secrets on (the default)"
# A plain docker run is never under the app's own AppArmor profile: on an
# AppArmor host it gets the runtime's (docker-default), elsewhere none. Both
# must start the app with only the command check, and say so.
reset
options '{}'
kernel="" label=""
read -r kernel </sys/module/apparmor/parameters/enabled 2>/dev/null || true
read -r label </proc/self/attr/current 2>/dev/null || true
env -i PATH="${BASE_PATH}" timeout 20 /usr/local/bin/secrets-guard /usr/bin/env > "${P}/guard.out" 2>&1
status=$?
if [ "${kernel}" = Y ]; then host="AppArmor host, label ${label% (*}"; else host="host without AppArmor"; fi
eq "${host}: the service starts" "${status}" 0
yes_ "${host}: only the command check is on" grep -qx 'PROTECT_SECRETS_LEVEL=cli-only' "${P}/guard.out"
yes_ "${host}: the log says so" grep -qE 'WARNING.*cli-only' "${P}/guard.out"
eq "${host}: the level is recorded for the hook" "$(cat /run/secrets-guard-level 2>/dev/null)" cli-only
options '{"protect_secrets":false}'
env -i PATH="${BASE_PATH}" timeout 20 /usr/local/bin/secrets-guard /usr/bin/env > "${P}/guard.out" 2>&1
eq "turned off after a start with it on: the service starts" "$?" 0
yes_ "the drop from cli-only to off is announced" grep -qx 'PROTECT_SECRETS_DROPPED=cli-only off' "${P}/guard.out"
eq "off is recorded for the hook" "$(cat /run/secrets-guard-level 2>/dev/null)" off
rm -f /run/secrets-guard-level

# --- 2. the Codex tab (start-codex) ----------------------------------------------
# start_codex: the launcher loops forever (restart menu); its first calls are the pin.
# The launcher is given as long as it needs (an emulated architecture is slow):
# it is over when it shows its menu, which it does after every launch, and is
# stopped there.
start_codex() {
    env -i PATH="${BASE_PATH}" HOME=/root bashio /usr/local/bin/start-codex < /dev/null > "${P}/start.out" 2>&1 &
    local pid=$! waited=0
    while [ "${waited}" -lt 600 ] && ! grep -q 'Codex exited' "${P}/start.out" 2>/dev/null; do
        sleep 0.2
        waited=$((waited + 1))
    done
    kill "${pid}" 2>/dev/null
    wait "${pid}" 2>/dev/null
    return 0
}
first_cwd() { grep -v -E '\|--version $' "${P}/codex.log" | head -1 | cut -d'|' -f2; }

echo "# start-codex"
reset
mkfake /data/npm/bin/codex "${IMG}"
mkdir -p /homeassistant /data/workdir
options '{"bypass_permissions":true,"model":"pins-model","extra_args":["--search","x y"]}'
start_codex
eq "bypass on: the bypass flag, the model, then extra_args" "$(launch_args)" \
    '["--dangerously-bypass-approvals-and-sandbox","--model","pins-model","--search","x y"]'
eq "launched in /homeassistant when it is there" "$(first_cwd)" /homeassistant
eq "the background service is matched to the CLI before the launch" \
    "$(codex_calls | head -2 | awk 'NR == 1 {print; next} {print $1}' | tr '\n' ';')" \
    "app-server daemon update --from-cli --yes;--dangerously-bypass-approvals-and-sandbox;"
yes_ "the exit menu names the version" grep -q "Codex exited. \[Codex CLI ${IMG}\]" "${P}/start.out"

reset
mkfake /data/npm/bin/codex "${IMG}"
mkdir -p /data/workdir
options '{"bypass_permissions":false}'
start_codex
eq "bypass off: the container's own sandbox setting, nothing else" "$(launch_args)" '["--sandbox","danger-full-access"]'
eq "launched in /data/workdir without /homeassistant" "$(first_cwd)" /data/workdir

reset
mkfake /data/npm/bin/codex "${IMG}"
mkdir -p /data/workdir
options '{"bypass_permissions":false,"extra_args":["--verbose","","--oss"]}'
start_codex
eq "bypass off: extra_args are appended, an empty one is dropped" "$(launch_args)" '["--sandbox","danger-full-access","--verbose","--oss"]'

reset
mkfake /data/npm/bin/codex "${IMG}"
mkdir -p /data/workdir
options '{"bypass_permissions":true,"model":"pins-model","extra_args":["--oss"],"launch_command":"touch /pins/launched"}'
start_codex
# Both together: the command ran (a launcher that crashed leaves no file), and the
# CLI was not launched in its place (a crash alone would also leave no call).
yes_ "launch_command replaces the Codex launch: the command ran" test -e "${P}/launched"
eq "launch_command replaces the Codex launch: the CLI itself is not launched" "$(launch_args)" ""
yes_ "launch_command: the launcher reached its menu" grep -q 'Codex exited' "${P}/start.out"

# --- 3. update-codex ----------------------------------------------------------------
echo "# update-codex"
reset
mkfake /data/npm/bin/codex 1.0.0
out="$(env -i PATH="${BASE_PATH}" /usr/local/bin/update-codex 2>&1)"
eq "no argument: exit 0" "$?" 0
eq "no argument: codex update" "$(codex_calls | tr '\n' ';')" "update;"
no_ "no argument: npm is not called" test -e "${P}/npm.log"
yes_ "no argument: no change is reported" grep -q 'Codex CLI: 1.0.0 (no change)' <<< "${out}"
rm -f "${P}/codex.log" "${P}/codex-args.jsonl"
out="$(env -i PATH="${BASE_PATH}" /usr/local/bin/update-codex 0.1.2 2>&1)"
eq "version: exit 0" "$?" 0
eq "version: npm install --global at the persistent prefix" "$(cat "${P}/npm.log")" \
    "/data/npm|install --global --no-audit --no-fund @openai/codex@0.1.2"
eq "version: codex update is not called" "$(codex_calls | tr '\n' ';')" ""
yes_ "version: the change is reported" grep -q 'Codex CLI: 1.0.0 -> 0.1.2' <<< "${out}"
yes_ "version: the session restart is advised" grep -q 'Restart the Codex session (not the add-on)' <<< "${out}"
rm -f "${P}/codex.log" "${P}/codex-args.jsonl"
touch "${P}/update-fails"
env -i PATH="${BASE_PATH}" /usr/local/bin/update-codex > /dev/null 2>&1
eq "a failing update keeps its exit status" "$?" 3
rm -f "${P}/update-fails"
touch "${P}/npm-fails"
env -i PATH="${BASE_PATH}" /usr/local/bin/update-codex 0.1.3 > /dev/null 2>&1
eq "a failing version install keeps its exit status" "$?" 4
rm -f "${P}/npm-fails" /usr/local/sbin/npm

# --- 4. provisioning, run on its own -----------------------------------------------
echo "# provision-extras"
provision() {
    env -i PATH="${BASE_PATH}" HOME=/root HA_TOKEN="${HA_TOKEN_IN:-}" HA_URL=http://homeassistant:8123 \
        CC_USER_MARKETPLACES="${MP_IN:-}" CC_USER_PLUGINS="${PL_IN:-}" CC_SKILLS_GIT="${GIT_IN:-}" \
        /usr/local/bin/provision-extras > "${P}/provision.out" 2>&1
}
changes() { codex_calls | grep -E '^(plugin marketplace add|plugin add|mcp add) ' | cut -d' ' -f1-4 | tr '\n' ';'; }
lists() { codex_calls | grep -E '^(plugin marketplace list|plugin list|mcp list)$' | tr '\n' ';'; }

reset
mkfake /data/npm/bin/codex "${IMG}"
HA_TOKEN_IN=EXAMPLE-ha-provision provision
eq "first run registers the browser server and, with a token, the Home Assistant one" "$(changes)" \
    "mcp add playwright --;mcp add hass-mcp --env;"
yes_ "first run completes" grep -q 'provisioning complete' "${P}/provision.out"
yes_ "the Home Assistant skill pack is synced into the CLI's skills" test -f /data/codex/skills/ha-automation/SKILL.md
yes_ "the registered hass-mcp carries the Home Assistant address and token" \
    grep -qF 'mcp add hass-mcp --env HA_URL=http://homeassistant:8123 --env HA_TOKEN=EXAMPLE-ha-provision -- hass-mcp' "${P}/codex.log"
rm -f "${P}/codex.log"
HA_TOKEN_IN=EXAMPLE-ha-provision provision
eq "second run changes nothing" "$(changes)" ""
yes_ "second run completes" grep -q 'provisioning complete' "${P}/provision.out"

rm -f "${P}/codex.log"
MP_IN='owner/market' PL_IN='extra@market' HA_TOKEN_IN=EXAMPLE-ha-provision provision
eq "a user marketplace and plugin are added, once" "$(changes)" "plugin marketplace add owner/market;plugin add extra@market;"
rm -f "${P}/codex.log"
MP_IN='owner/market' PL_IN='extra@market' HA_TOKEN_IN=EXAMPLE-ha-provision provision
eq "and not again" "$(changes)" ""

reset
mkfake /data/npm/bin/codex "${IMG}"
provision
no_ "no HA token: hass-mcp is not registered" grep -q 'mcp add hass-mcp' "${P}/codex.log"

reset
mkfake /data/npm/bin/codex "${IMG}"
mkdir -p /data/codex
flock /data/codex/.provision.lock sleep 4 &
locker=$!
sleep 0.5
provision
wait "${locker}"
yes_ "a second concurrent run skips" grep -q 'provisioning already running' "${P}/provision.out"
no_ "a skipped run calls nothing" test -s "${P}/codex.log"

reset
mkfake /data/npm/bin/codex "${IMG}"
mkdir -p /data/codex/skills/ha-automation /data/codex/skills/mine
echo edited > /data/codex/skills/ha-automation/SKILL.md
echo my-own > /data/codex/skills/mine/SKILL.md
provision
yes_ "a bundled skill edited in place is restored" cmp -s /data/codex/skills/ha-automation/SKILL.md /opt/ha-skills/ha-automation/SKILL.md
eq "a skill of the user's own is left alone" "$(cat /data/codex/skills/mine/SKILL.md)" my-own

repo=/pins/skills-repo
rm -rf "${repo:?}"
mkdir -p "${repo}/alpha" "${repo}/notes"
echo alpha-v1 > "${repo}/alpha/SKILL.md"
echo not-a-skill > "${repo}/notes/README.md"
gitc() { git -C "${repo}" -c user.name=pins -c user.email=pins@localhost "$@" > /dev/null 2>&1; }
git init -q "${repo}"
gitc add -A
gitc commit -qm one
GIT_IN="${repo}" provision
yes_ "skills_git: cloned" grep -q 'skills_git cloned' "${P}/provision.out"
eq "skills_git: a directory with SKILL.md becomes a skill" "$(cat /data/codex/skills/alpha/SKILL.md 2>/dev/null)" alpha-v1
no_ "skills_git: a directory without SKILL.md does not" test -e /data/codex/skills/notes
echo alpha-v2 > "${repo}/alpha/SKILL.md"
gitc commit -qam two
GIT_IN="${repo}" provision
yes_ "skills_git: pulled on the next run" grep -q 'skills_git pulled' "${P}/provision.out"
eq "skills_git: the skill follows the repository" "$(cat /data/codex/skills/alpha/SKILL.md)" alpha-v2
gitc rm -rq alpha
gitc commit -qm three
GIT_IN="${repo}" provision
no_ "skills_git: a skill removed from the repository is removed" test -e /data/codex/skills/alpha
yes_ "skills_git: the removal is logged" grep -q 'skills_git: removed alpha' "${P}/provision.out"
eq "skills_git: a skill of the user's own stays" "$(cat /data/codex/skills/mine/SKILL.md 2>/dev/null)" my-own

# --- 5. agent-ask, the health check and the morning digest ---------------------------
# Both loops are the core's; they ask the engine's agent-ask. What reaches Codex is
# the restricted profile with the prompt on stdin, and no Supervisor or Home
# Assistant credential in its environment.
echo "# agent-ask"
ask_fakes() {
    local bin=/pins/bin
    rm -rf "${bin:?}"
    mkdir -p "${bin}"
    mkfake /data/npm/bin/codex "${IMG}"
    cat > "${bin}/curl" <<'EOF'
#!/bin/bash
printf '%q ' "$@" >> /pins/curl.log; echo >> /pins/curl.log
cat >> /pins/curl-stdin.log
case "$*" in
    *core/api/states*)
        echo '[{"entity_id":"weather.home","state":"sunny","attributes":{"friendly_name":"Pins Weather","temperature":21}},
{"entity_id":"light.hall","state":"on","attributes":{"friendly_name":"Pins Hall"}}]' ;;
    *)
        printf '2026-09-16 18:19:00.001 ERROR (MainThread) [homeassistant.components.pins] Setup failed: PINS-LOG-MARK\n200' ;;
esac
EOF
    printf '#!/bin/bash\necho "Configuration valid"\n' > "${bin}/check"
    printf '#!/bin/bash\nprintf "%%s\\n" "$1|$2" >> /pins/notify.log\n' > "${bin}/notify"
    chmod +x "${bin}/curl" "${bin}/check" "${bin}/notify"
}
# The names the core never lets reach an engine child (the Supervisor and Home
# Assistant credentials and addresses), read from the core this image ships:
# its own FORBIDDEN_ENV in server/prompt/run.js, evaluated in that module, so
# this file never types the list and cannot fall behind it. If the core renames
# or drops the set, reading it fails and so does every check below.
core_forbidden_env() {
    node -e '
const Module = require("node:module");
const file = "/opt/agent-console/server/prompt/run.js";
const m = new Module(file, null);
m.filename = file;
m.paths = Module._nodeModulePaths(require("node:path").dirname(file));
m._compile(`${require("node:fs").readFileSync(file, "utf8")}\nmodule.exports.__forbiddenEnv = [...FORBIDDEN_ENV];`, file);
const names = m.exports.__forbiddenEnv;
if (!Array.isArray(names) || names.length === 0) process.exit(1);
process.stdout.write(names.join("\n") + "\n");'
}
forbidden_env=()
while IFS= read -r name; do forbidden_env+=("${name}"); done < <(core_forbidden_env)
yes_ "the core's list of names kept from engine children was read" test "${#forbidden_env[@]}" -gt 0
# The loops' own environment when addon-run starts them: every one of those names set.
loop_env=(env -i PATH="${BASE_PATH}" HOME=/root)
for name in "${forbidden_env[@]}"; do loop_env+=("${name}=EXAMPLE-${name}"); done
# The names of the core's list that reached the CLI, from the recorded environment.
leaked_env() {
    local name leaked=""
    for name in "${forbidden_env[@]}"; do
        if grep -qE "(^|,)${name}(,|\$)" "${P}/codex-env.log"; then leaked="${leaked}${name} "; fi
    done
    printf '%s' "${leaked}"
}
run_digest() {
    "${loop_env[@]}" CC_DIGEST_CURL=/pins/bin/curl CC_DIGEST_NOTIFY_CMD=/pins/bin/notify \
        timeout 120 /usr/local/bin/cc-digest --once > /dev/null 2> "${P}/digest.err" < /dev/null
}
run_monitor() {
    mkdir -p /pins/monitor-data
    "${loop_env[@]}" CC_MONITOR_CURL=/pins/bin/curl CC_MONITOR_CHECK_CMD=/pins/bin/check \
        CC_MONITOR_NOTIFY_CMD=/pins/bin/notify CC_MONITOR_DATA_DIR=/pins/monitor-data CLAUDE_MONITOR_HOURS=1 \
        timeout 120 /usr/local/bin/cc-monitor --once > /dev/null 2> "${P}/monitor.err" < /dev/null
}
# The one-shot question's command line, as it was recorded: the restricted
# profile (the full list is proven by the argument smoke), with this shape.
ask_shape() {
    jq -c 'select(.[0] == "exec") | [.[0], (index("--ephemeral") != null), (.[index("--sandbox") + 1]),
        .[index("--output-schema") + 1], (map(startswith("mcp_servers.")) | any | not), .[-1]]' \
        "${P}/codex-args.jsonl" | head -1
}
ASK_SHAPE='["exec",true,"read-only","/opt/agent-console/adapter/ask-schema.json",true,"-"]'

reset
ask_fakes
/opt/codex-npm/bin/codex features list > /dev/null 2>&1 || true
out="$(printf 'PINS-QUESTION' | env -i PATH="${BASE_PATH}" HOME=/root /usr/local/bin/agent-ask 2>"${P}/ask.err")"
eq "agent-ask: exit 0 with an answer" "$?" 0
eq "agent-ask: the answer is the text of the agent's answer object" "${out}" "Good morning from the pins"
eq "agent-ask: Codex is called with the restricted one-shot profile" "$(ask_shape)" "${ASK_SHAPE}"
eq "agent-ask: the question goes in on stdin" "$(cat "${P}/codex-stdin.txt")" PINS-QUESTION
eq "agent-ask: it runs the persistent CLI" "$(jq -rs 'map(.) | length > 0' "${P}/codex-args.jsonl")" true
eq "agent-ask: with the prompt home, never the console's" "$(cat "${P}/codex-home.log")" /data/codex-prompt
reset
ask_fakes
printf '' | env -i PATH="${BASE_PATH}" HOME=/root /usr/local/bin/agent-ask > /dev/null 2>&1
eq "agent-ask: no question: it refuses and fails" "$?" 1
reset
ask_fakes
touch "${P}/codex-silent"
printf 'PINS-QUESTION' | env -i PATH="${BASE_PATH}" HOME=/root /usr/local/bin/agent-ask > /dev/null 2>&1
eq "agent-ask: an agent that answers nothing fails" "$?" 1

echo "# cc-digest"
reset
ask_fakes
touch "${P}/log-env"
run_digest
eq "digest: states are fetched from the Supervisor, no credential in argv" "$(head -1 "${P}/curl.log")" \
    "-K - -sS http://supervisor/core/api/states "
eq "digest: the Supervisor bearer travels on stdin, not argv" "$(cat "${P}/curl-stdin.log")" \
    'header = "Authorization: Bearer EXAMPLE-SUPERVISOR_TOKEN"'
eq "digest: Codex is called with the restricted one-shot profile" "$(ask_shape)" "${ASK_SHAPE}"
yes_ "digest: the prompt goes in on stdin and carries the snapshot as data" \
    bash -c 'grep -q "====HOME SNAPSHOT====" /pins/codex-stdin.txt && grep -q "Pins Weather" /pins/codex-stdin.txt'
yes_ "digest: the CLI's environment was recorded" test -s "${P}/codex-env.log"
eq "digest: none of the core's kept-back names in the CLI's environment" "$(leaked_env)" ""
eq "digest: the answer is pushed with its title" "$(cat "${P}/notify.log")" "Good morning from the pins|Codex · Morning briefing"

reset
ask_fakes
touch "${P}/codex-silent"
run_digest
no_ "digest: an empty answer is not pushed" test -s "${P}/notify.log"
yes_ "digest: an empty answer is logged" grep -q "^\[cc-digest\] the briefing produced nothing" "${P}/digest.err"

echo "# cc-monitor"
reset
ask_fakes
touch "${P}/log-env"
run_monitor
eq "monitor: Codex is called with the restricted one-shot profile" "$(ask_shape)" "${ASK_SHAPE}"
yes_ "monitor: the prompt goes in on stdin and carries the log as data" grep -q PINS-LOG-MARK "${P}/codex-stdin.txt"
yes_ "monitor: the CLI's environment was recorded" test -s "${P}/codex-env.log"
eq "monitor: none of the core's kept-back names in the CLI's environment" "$(leaked_env)" ""
eq "monitor: a finding is pushed with its title" "$(cat "${P}/notify.log")" "Good morning from the pins|Codex · HA health check"

# The one-shot question itself, whatever its caller passes: the loops above
# already strip their credentials, so this asks agent-ask directly with every
# name of the core's list set, and none may reach the CLI.
echo "# agent-ask"
reset
ask_fakes
touch "${P}/log-env"
printf 'PINS-QUESTION\n' | "${loop_env[@]}" /usr/local/bin/agent-ask > "${P}/ask.out" 2> "${P}/ask.err"
eq "one-shot: the question is answered" "$(cat "${P}/ask.out")" "Good morning from the pins"
yes_ "one-shot: the CLI's environment was recorded" test -s "${P}/codex-env.log"
eq "one-shot: none of the core's kept-back names reach the CLI from its caller" "$(leaked_env)" ""

# --- 6. a prompt API run is not counted twice ----------------------------------------
# The core counts prompt runs from its audit log; agent-usage counts the console's
# session files. A run must therefore leave no session file: what agent-usage
# prints is the same before and after one, and the check can see a run that does.
echo "# agent-usage and prompt runs"
reset
ask_fakes
mkdir -p /data/codex/sessions/2026/09/01
printf '%s\n' '{"timestamp":"2026-09-01T10:00:00Z","type":"turn_context","payload":{"turn_id":"c","model":"gpt-6-astra"}}' \
    '{"timestamp":"2026-09-01T10:00:01Z","type":"token_usage_record","payload":{"turn_id":"c","usage":{"input_tokens":3,"output_tokens":4}}}' \
    > /data/codex/sessions/2026/09/01/rollout-console.jsonl
# The same CLI, reached through a wrapper that drops the flag.
cat > "${P}/prompt-cli-leaky" <<'EOF'
#!/bin/bash
args=()
for a in "$@"; do [ "${a}" = --ephemeral ] || args+=("${a}"); done
exec /data/npm/bin/codex "${args[@]}"
EOF
chmod +x "${P}/prompt-cli-leaky"
cat > "${P}/prompt-run.js" <<'EOF'
const { run } = require('/opt/agent-console/server/prompt/run');
run({ bin: process.argv[2], cwd: '/data/codex-prompt', prompt: 'hello', mode: 'read', intents: [] })
  .then((outcome) => console.log(JSON.stringify(outcome)));
EOF
# agent-usage speaks the core's incremental --files/--parse protocol, not a bare
# dump; this drives it as the core's ha-usage would, one S/L.../E round per file,
# and prints every record found, sorted for a stable comparison.
cat > "${P}/usage-record.py" <<'PYEOF'
import json
import subprocess

paths = [p for p in subprocess.run(
    ['/usr/local/bin/agent-usage', '--files'], capture_output=True, check=True,
).stdout.decode().split('\0') if p]
proc = subprocess.Popen(['/usr/local/bin/agent-usage', '--parse'], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
records = []
for i, path in enumerate(paths):
    with open(path, encoding='utf-8') as fh:
        lines = fh.read().splitlines()
    payload = [json.dumps(['S', str(i), None])] + [json.dumps(['L', line]) for line in lines] + [json.dumps(['E', str(i)])]
    proc.stdin.write(('\n'.join(payload) + '\n').encode())
    proc.stdin.flush()
    proc.stdout.readline()  # S ack (null)
    for _ in lines:
        records.extend(json.loads(proc.stdout.readline()))
    proc.stdout.readline()  # E ack ({"state": ...})
proc.stdin.close()
proc.wait()
print(json.dumps(records, sort_keys=True))
PYEOF
usage_record() {
    local out status
    out="$(env -i PATH="${BASE_PATH}" CODEX_HOME=/data/codex python3 "${P}/usage-record.py")"
    status=$?
    printf '%s\nexit %s\n' "${out}" "${status}"
}
session_files() { { ls /data/codex/sessions/*/*/*/* /data/codex-prompt/sessions/*/*/*/*; } 2>/dev/null | wc -l; }
prompt_run() {
    (cd /opt/agent-console && env -i PATH="${BASE_PATH}" HOME=/root timeout 120 /usr/local/bin/node "${P}/prompt-run.js" "$1" > "${P}/prompt-run.out" 2>&1)
}
before="$(usage_record)"
eq "agent-usage reads the console's session" "$(head -1 <<< "${before}" | jq -c 'map([.input, .output, .model]) ')" '[[3,4,"gpt-6-astra"]]'
eq "one session file exists before a run" "$(session_files)" 1
prompt_run /data/npm/bin/codex
yes_ "a prompt run reached the CLI" test -s "${P}/codex-home.log"
eq "a prompt run leaves no session file in either home" "$(session_files)" 1
eq "agent-usage is unchanged by a prompt run" "$(usage_record)" "${before}"
prompt_run "${P}/prompt-cli-leaky"
eq "a run that drops --ephemeral leaves a session file" "$(session_files)" 2

echo
echo "${pass} passed, ${fail} failed"
[ "${fail}" -eq 0 ]
