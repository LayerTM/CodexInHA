# Changelog

## Unreleased

- Base image 9.6.0 → [9.7.0](https://github.com/hassio-addons/app-debian-base/releases/tag/v9.7.0): the add-on stops
  faster and the log no longer reports each step of starting and stopping.
- hass-mcp 0.12.1 → [0.12.3](https://github.com/voska/hass-mcp/releases/tag/v0.12.3): more secrets are redacted, and a
  `toggle`, `turn_on` or `turn_off` with a target it does not support is refused.

## 0.6.2

- Fixed: when the safety backup before a change failed, Codex was not told, and no further backup was tried for ten
  minutes. Codex is now told that there is no new restore point and why, and the next risky change tries again. A patch
  of several files makes one attempt.
- Security: typed secrets (tokens, passwords, API keys, alarm and lock codes) in a command or a tool's arguments are now
  masked in the audit log (`ha-audit`). A secret passed without a name that marks it is not recognised.
- Fixed: service calls made through any Home Assistant address, or with `hass-cli`, are now recorded in the audit log.
- ha-agent-core 0.18.0 → [0.18.1](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.18.1): the three changes
  above and newer console font files (`@fontsource/jetbrains-mono` 6.0.2), which add the Vietnamese letters and leave
  `Ă` to the browser's fallback font.
- hass-mcp 0.8.2 → [0.12.1](https://github.com/voska/hass-mcp/releases/tag/v0.12.1). In the console's Home Assistant
  tools, a zero or negative limit for listing or searching entities is refused, the error log's integration filter
  also matches the integration's submodules and custom components, a `toggle` of a cover is now refused (open or close
  it instead), complete entity lists are no longer cut off, date and time values with an offset are converted to UTC,
  errors from Home Assistant are reported instead of an empty list, and an accepted Home Assistant restart is reported
  as accepted.
- Debian packages from the 2026-12-31 snapshot.

## 0.6.0

- Fixed: changes made in the console were not written to the audit log (`ha-audit`) and no automatic backup was made
  before a risky change, although the documentation and Codex's own instructions said both happen. Both now do: a
  backup before a Core restart, stop or update, before removing files in your configuration and before Codex edits
  them with its file editing tool, and a line in the log for those edits, for service calls made through the
  Supervisor's address, Core and backup commands and tool server changes. The documentation says what is not covered.
- Security: `ws` 8.23.4 (was 8.23.3; [release notes](https://github.com/websockets/ws/releases/tag/8.23.4)) fixes two
  denial-of-service flaws a connected peer could trigger:
  [GHSA-8862-65x6-997w](https://github.com/websockets/ws/security/advisories/GHSA-8862-65x6-997w), which applies to the
  app's connection to Home Assistant, and
  [GHSA-25qv-j4h4-x525](https://github.com/websockets/ws/security/advisories/GHSA-25qv-j4h4-x525), which applies to
  that connection and to the console's terminal socket.
- A request from the AI Agent integration can now list cameras, and the model looks at one of them when the question
  needs it, at most three pictures per request. Only the listed cameras can be looked at. This needs a version of the
  integration that sends the list.
- ha-agent-core 0.17.3 → [0.18.0](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.18.0): the two changes
  above, `playwright-core` 1.66.1 in the dashboard screenshot helper, and a camera that answers with an animated picture
  no longer leaves its frames in the prompt server's work folder.
- Codex CLI 0.179.0 → [0.180.0](https://github.com/openai/codex/releases/tag/rust-v0.180.0).
- hass-mcp 0.6.3 → [0.8.2](https://github.com/voska/hass-mcp/releases/tag/v0.8.2). The console's Home Assistant tools
  can now read the configuration of an automation or a script and the traces of an automation's runs, with sensitive
  values redacted by default, and render a template. An entity search that ends in a kind of device ("porch lamp") and
  finds nothing is tried again without that word, among devices of that kind. hass-mcp now refuses to start when the
  Home Assistant token contains a space or is too short to be one. Should that token turn up in a hass-mcp result or
  error, it is now shown as `***` (dashboard configurations are returned as stored), and a WebSocket request that
  Home Assistant does not answer gives up after 30 seconds.
- Home Assistant CLI 6.1.1 → [6.2.0](https://github.com/home-assistant/cli/releases/tag/6.2.0).
- The image takes its Debian packages from the 2026-12-24 snapshot (was 2026-12-17).
- Assist and the AI Agent integration could answer "Sorry — I couldn't finish that response" although Codex had
  answered: when Codex sent a separate note to the user after its answer, the app took the note for the answer. The
  app now keeps the answer, unless Codex went on to call Home Assistant after it.
- The health check could stay silent about a problem it had found, or report one that was not there, and the morning
  briefing could arrive without its alerts: there too, a separate note from Codex after its answer replaced the answer.
  Both now use the answer itself. When Codex gives none, the health check says that it is not producing an answer.
- When the account limits cannot be read, the app now passes on why — for example that it is not signed in, that
  Codex did not answer in time, or which request it refused — so that the log can name the reason.

## 0.5.1

- With Codex CLI 0.178.0 or later, Assist and the AI Agent integration answered "Sorry — I couldn't finish that
  response" to every request that reads or changes Home Assistant. Version 0.5.0 is affected too: it gets the new CLI
  at its next start with Auto-Update on, from the Update Codex button, or from `update-codex` or `codex update` in a
  shell tab. The CLI now also reports tools of its own that reach nothing by themselves (the script runner and the
  tool lookup it calls Home Assistant through), and the app took each report for a forbidden action. The app now
  accepts these reports; every Home Assistant call is still checked against the tools the request allows, and any
  other kind of tool call is still refused.
- Codex CLI 0.175.0 → [0.179.0](https://github.com/openai/codex/releases/tag/rust-v0.179.0).
- Playwright MCP 0.0.86 → [0.0.88](https://github.com/microsoft/playwright-mcp/releases/tag/v0.0.88).
- yq 4.54.3 → [4.55.1](https://github.com/mikefarah/yq/releases/tag/v4.55.1).
- The image takes its Debian packages from the 2026-12-17 snapshot (was 2026-12-10).
- Node.js 26.15.0 → [26.15.1](https://github.com/nodejs/node/releases/tag/v26.15.1).
- ha-agent-core 0.17.2 → [0.17.3](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.17.3): the console's terminal socket uses `ws` 8.23.3 and the dashboard screenshot helper `playwright-core` 1.66.0.

## 0.5.0

- New option `core_certificate_check`: `warn` (the default, as before) or `enforce`. With `enforce`, the app refuses to
  connect to Home Assistant over HTTPS unless the certificate is one you trusted: the SHA-256 pin in
  `core_certificate_sha256` (then only the pin counts), a certificate kept under `/ssl`, or a trusted public chain
  naming the same DNS names and IP addresses as one under `/ssl`. Nothing is sent on a refused connection; the log
  shows an error, a Home Assistant notification says how to trust the certificate, and a read ends degraded with the
  reason `core-certificate-refused` in the chat health and the audit log. The default does not change.
- With `warn`, the warning and the notification for an unverified certificate no longer say a later version may
  refuse it; a certificate `enforce` would refuse but `warn` accepts is logged once as information.
- A certificate file under `/ssl` may hold a single DER certificate as well as PEM certificates.
- ha-agent-core 0.16.2 → [0.17.2](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.17.2): the console's terminal socket uses `ws` 8.23.2, a security fix for two high-severity denial-of-service flaws ([GHSA-rx28-c24h-x234](https://github.com/advisories/GHSA-rx28-c24h-x234), [GHSA-w7p6-25gg-jppr](https://github.com/advisories/GHSA-w7p6-25gg-jppr)); and a confirmed write that acts on the same entity twice (for example "turn the lights on, then off") now waits until Home Assistant shows the effect of the first action before sending the second, so the two commands no longer reach the device out of order.
- Codex CLI 0.173.0 → [0.175.0](https://github.com/openai/codex/releases/tag/rust-v0.175.0).
- Node.js 26.14.0 → [26.15.0](https://github.com/nodejs/node/releases/tag/v26.15.0).
- The image takes its Debian packages from the 2026-12-10 snapshot (was 2026-12-02).
- `homeassistant-cli` 1.0.0 → 1.0.1 and `hass-mcp` 0.6.2 → 0.6.3 (Python tools).

## 0.4.5

- ha-agent-core 0.16.2 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.16.2)): the console's terminal socket uses `ws` 8.23.1 and the dashboard screenshot helper `playwright-core` 1.65.2.
- Codex CLI 0.173.0 ([release notes](https://github.com/openai/codex/releases/tag/rust-v0.173.0)).
- Home Assistant CLI 6.0.0 → [6.1.1](https://github.com/home-assistant/cli/releases/tag/6.1.1).
- The image takes its Debian packages from the 2026-12-02 snapshot (was 2026-11-26).
- Node.js 26.13.1 → [26.14.0](https://github.com/nodejs/node/releases/tag/v26.14.0).

## 0.4.4

- The morning briefing could say all was well while an alert condition held, such as a water leak. It is now given
  every alert the proactive alerts would raise on the same reading with the same `alert_*` options, critical ones
  first, whether or not `proactive_alerts` is on, and Codex is asked to state them before anything else. Low batteries
  in the briefing follow `alert_battery_below` (default 15) instead of a fixed 20; at 0 the briefing does not mention
  batteries.
- When Home Assistant's states cannot be read, no briefing is sent and the log says why, instead of a briefing written
  from empty data.
- A briefing longer than 1500 characters is now cut at its end, not its beginning.
- `ha-shot` no longer guesses the Home Assistant address: it stops with a message when `HA_URL` is not set. The app
  sets `HA_URL` at start, so screenshots taken inside it work as before.
- ha-agent-core 0.16.1 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.16.1)).

## 0.4.3

- When Home Assistant serves HTTPS, the app's Prompt API checks the certificate on every connection to it. It is
  accepted when its chain leads to an authority Node trusts, or when it is a certificate kept under `/ssl` or named by
  the new `core_certificate_sha256` option (its SHA-256 fingerprint). Otherwise the log and a Home Assistant
  notification give the fingerprint. In this version the connection is still made; a later version may refuse it. The
  certificate's name is not checked. Home Assistant without HTTPS is not affected.
- A device named by an alias can now be proposed: only when no entity matches by name or id, Home Assistant, asked for
  it by id, returns the very device it matched for the alias, and no other exposed device looks the same. Otherwise the
  matches are listed for you to choose.
- ha-agent-core 0.16.0 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.16.0)).

## 0.4.2

- On Home Assistant 2026.12 a proposal names only a device that Home Assistant exposes to its assistant. A device
  that was not exposed, and whose id is part of an exposed device's id, could be taken for an exposed one and
  proposed. The add-on now reads Home Assistant's own list of exposed entities; when that list cannot be read,
  nothing is proposed.
- On Home Assistant 2026.12 a device name that only matches part of other names is reported as not found, as on
  earlier versions, instead of as an ambiguous device with no candidates to choose from.
- When a device name is ambiguous, or matches a device that cannot be pinned to one entity, the answer lists every
  exposed device that answers to it, including those that carry the name only as an alias. A device matched by an
  alias is listed for you to choose, never proposed by itself.
- A proactive alert that is already active clears only once the value is back past its threshold by that rule's
  margin, so a reading that hovers at the threshold is one alert. New options: `alert_co2_margin` (default 100 ppm:
  with the threshold at 1400, an active CO2 alert clears at 1300), and `alert_battery_margin`, `alert_temp_margin`
  and `alert_humidity_margin` (default 0); 0 means no margin.
- An alert check that cannot read the states no longer clears the active alerts, so they are not notified again at
  the next check.
- The image is built on hassio-addons debian-base 9.6.0 (Debian 13.8, bashio 0.20.0) and takes its Debian packages
  from the 2026-11-26 snapshot.
- ha-agent-core 0.15.3 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.15.3)), which also
  updates several packages of the add-on's server.

## 0.4.1

- Chromium's shared-memory decision now reads the first `/dev/shm` mount line, so it also works where the container
  runtime stacks two mounts there (the packaged test errored out and never set `--disable-dev-shm-usage`).
- ha-agent-core 0.15.1 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.15.1)): the engine session check no longer
  fails when the engine starts slowly (an emulated or loaded host).
- A Prompt API run is no longer offered child agent tools. The model's own settings could make the CLI offer them although
  the multi-agent feature was switched off, and a child agent started without the parent's history did start (with the
  parent's read-only sandbox and tool set); the run now turns child agents off explicitly. The console keeps them.
- Codex CLI 0.172.0.
- The image installs the Codex CLI from a lockfile that names the CLI and its platform builds by integrity, so a registry
  serving a different tarball under the same version fails the build instead of shipping.
- hass-mcp 0.6.2 ([release notes](https://github.com/voska/hass-mcp/releases/tag/v0.6.2)): entity ids, domains and
  services are validated before a request is made.
- The image is built reproducibly: its base image, the Debian packages (from a fixed snapshot), the `ha` and `yq`
  binaries and every Python package are fixed by digest or hash, so two builds of one release give the same image.
- The build and release workflows install their own tools from hash-locked requirements and stop on any failed step
  of a pipeline, and a release is offered only with the image that was tried before it.

## 0.4.0

- The add-on is installed from a prebuilt image instead of being built on the device: an install or update downloads
  the image that was built and tried before the release, and no longer compiles anything on the Home Assistant host.
- Built on ha-agent-core 0.15.0 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.15.0)):
  `ws` 8.23.0 fixes a memory-exhaustion flood against the console's terminal socket, and a one-finger swipe scrolls the
  console history on a touch screen.
- Home Assistant CLI 6.0.0 ([release notes](https://github.com/home-assistant/cli/releases/tag/6.0.0)).
- Codex CLI 0.170.0.
- Playwright MCP 0.0.86.

## 0.3.8

- Codex CLI 0.169.0.
- The agent's instructions say that from Supervisor 2026.12 tools needing raw sockets (nmap, tcpdump) do not work, and point to curl and the Home Assistant API.

## 0.3.7

- Built on ha-agent-core 0.14.0 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.14.0)).
- Codex CLI 0.167.2.
- Home Assistant CLI 5.7.0 ([release notes](https://github.com/home-assistant/cli/releases/tag/5.7.0)).
- A skill installed from the console (under `/data/home/.agents/skills`) no longer reaches requests from Assist,
  automations and the Prompt API, even when the request names it with `$name`: each such request runs with an
  empty home directory of its own. This closes the known limit stated for 0.3.6. The console keeps every skill.
- When Codex refuses a request's sign-in, the add-on now says which one was refused: the API key set in the
  add-on's options, or the console's ChatGPT sign-in. Home Assistant can then advise checking or replacing the key
  instead of suggesting to set one.
- The health check and the morning briefing ask Codex their question the same way: in an empty home of its own,
  and with none of the Supervisor or Home Assistant credentials and addresses in its environment. Before this
  version the question ran in the console's home and saw the Home Assistant addresses.
- Codex's background service now runs the same version as the Codex CLI the add-on installed. Before this
  version the service kept its own copy of the CLI and updated it on its own schedule, so after an update the
  console showed "A background Codex service is running …, older than your Codex CLI …", and after a rollback
  the service stayed on the newer version. The first console start after the CLI version changes (the update
  button, Auto-Update, `update-codex <version>`, or `npm install` / `codex update` in a shell tab) now gives the
  service the installed CLI and keeps it there. Requests from Assist, automations and the Prompt API do not use
  this service.
- When the stored Codex CLI cannot run, the add-on's start now logs "Could not determine the Codex CLI version
  for the image sync" and carries on, as intended. Before this version reading the CLI's version ended the start.
- Every pull request now builds the add-on image for each architecture and checks that the bundled Codex CLI
  runs, accepts each command line the Prompt API builds, and that start-up, the console launcher, both update
  paths, provisioning, the secrets guard, the health check and the morning digest behave as recorded.

## 0.3.6

- Built on ha-agent-core 0.13.1 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.13.1)).
- An answer from Assist, automations and the Prompt API is returned as soon as Codex reports its result, no
  longer after the Codex process has finished shutting down; anything Codex writes after its result is dropped.
- The core's warm-session option is not offered by this add-on: every request still starts a fresh Codex
  process, as before.
- A device assigned to an area is no longer refused as ambiguous when it is off: asking for the light in an
  area acts on that device whether it is on or off.
- When the agent cannot act on a request, the reason is now stated in full instead of being cut short.
- A long secret no longer starts streaming to the screen before it is hidden.
- Signing in with an API key did not work before this version: the add-on handed the key to Codex under a
  name Codex does not read, so every request from Assist, automations and the Prompt API failed with an
  authentication error. The key is now handed over under the name Codex reads. The console itself is not covered
  by this: it still needs `codex login` (or `codex login --with-api-key`), as before.
- Requests from Assist, automations and the Prompt API no longer see Codex's own built-in skills. Before this
  version every such request carried a list of the available skills, and a `$name` in the request text (such
  as `$imagegen`) put that skill's full instructions into the request. The console is unchanged and keeps
  every skill. Known limit: a skill installed under `/data/home/.agents/skills` is still put into such a
  request when the request text names it with `$name`; a later version closes this.
- A program that runs the `test` command by name gets the system one again. The bundled hass-mcp package
  installed a development launcher under that name ahead of it on the path; the launcher is no longer
  installed, and the image is not built if a bundled command hides a system command.
- Node.js 26.13.1, Codex CLI 0.167.1, yq 4.54.3 and Playwright MCP 0.0.85.

## 0.3.5

- Built on ha-agent-core 0.12.0 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.12.0)).
- Home Assistant cuts a single tool call off after 60 seconds, however long the action would take. The agent
  now reads that as a clear message (the tool was cut off at its limit and the action may not have
  finished) instead of a bare timeout, and the call is recorded as failed. The agent's own tool time limit is
  raised above Home Assistant's, so the message always comes from Home Assistant's side.
- A very large answer from Home Assistant, from many devices that were each large, could run the add-on out
  of memory; it now has its own memory budget. Asking Assist for a device on an install too large for that
  now says Home Assistant's answer is too large, instead of asking you to try again.
- The console page reloads its stylesheets and scripts by itself, up to five times over about 30 seconds,
  when they do not arrive, and then says the console could not load.
- The console's menus stay on the screen on a narrow window.
- A confirmed action or a console service call returns at once or completes in Home Assistant. Stopping or
  restarting the add-on does not stop a script it started (measured on Home Assistant 2026.10.4). This
  corrects the 0.3.4 note below: a script with a delay runs to its end whether the agent finishes, disconnects,
  or the add-on is stopped or restarted.

## 0.3.4

- Built on ha-agent-core 0.11.5 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.11.5)):
  a Home Assistant action that is still running when the agent finishes or disconnects is no longer cancelled
  halfway; for example a script with a delay now runs to its end. A request nobody is waiting for is closed
  after one hour at the latest.

## 0.3.3

- Built on ha-agent-core 0.11.4 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.11.4)):
  on an installation with a large list of entity states, every confirmed action through Assist failed; the list
  is now read as it arrives and large tool catalogs, live context and tool answers no longer fail either.
  An answer past its bound is refused and named as too large instead of reported as success or silence.
- Codex CLI 0.166.0, Playwright MCP 0.0.84 and base image 9.5.2.

## 0.3.2

- Built on ha-agent-core 0.11.3 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.11.3)):
  changing the personal skills repository option now replaces the cached clone with a fresh clone of the new
  repository; before, the old repository kept being pulled.

## 0.3.1

- The configuration folder is declared with the map type `app_config`; the Supervisor deprecated `addon_config`
  and logged a warning at every start. The folder is the same one, mounted at the same path.
  Needs Supervisor 2026.07.1 or newer (older ones skip the store entry; the installed version keeps running).
- Built on ha-agent-core 0.11.2 ([release notes](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.11.2)):
  the `hass-mcp` registration follows the current Home Assistant URL and token at every start, so a
  changed token replaces it and a removed token unregisters it.
- Codex CLI 0.164.0 → 0.165.0 ([release notes](https://github.com/openai/codex/releases/tag/rust-v0.165.0))
- Node.js 26.12.1 → 26.13.0, now Long Term Support ([release notes](https://github.com/nodejs/node/blob/main/doc/changelogs/CHANGELOG_V26.md#26.13.0))

## 0.3.0

- New option `protect_secrets`, on by default: Codex can no longer read or
  change the files where Home Assistant keeps credentials — `secrets.yaml`,
  `.storage/auth`, `.storage/auth_provider.homeassistant`,
  `.storage/core.config_entries`, `.storage/application_credentials`,
  `.cloud/`, the TLS private keys in `/ssl` — nor open the archives in
  `/backup`. The app now ships its own AppArmor profile: the console, every
  tab, the prompt API and everything Codex runs are confined so that the
  kernel refuses these files, and Codex checks each command first so it gets
  a clear reason instead of an error.
  The documentation's new "Security and privacy" section lists what is
  protected and what is not. On a host without AppArmor only the command
  check is on, and the start-up log says so. Turn the option off to give
  Codex the files. Whenever the app starts with less protection than before
  (the option turned off, or the kernel half lost), Home Assistant shows a
  notification with the reason.
- The `ha-debug` skill lists integrations through the Home Assistant API
  instead of reading `.storage/core.config_entries`.
- hass-mcp 0.6.1.

## 0.2.1

- The image is built on Debian base 9.5.1 (curl, xz-utils and ca-certificates
  security updates), Node.js 26.12.1, Codex CLI 0.164.0, Home Assistant CLI
  5.6.0 and Pillow 13.0.0.
- A pin that falls behind its upstream now fails the build of the commit that
  would release it, so a release cannot ship a stale base image or tool.

## 0.2.0

- `POST /api/prompt` accepts `memory` on a read: facts the user chose to keep
  across conversations, handed to the run as data before the conversation
  history. The answer carries `memory_change` (`remember`, `forget`) when the
  message asks to remember or forget something; forgetting is limited to the
  ids the request sent. `memory` is listed in `request_fields`, the facts are
  held to `memory_max_bytes` (16 KiB, published in `/api/status`) and a
  request past it is refused with `memory_too_large`. The add-on keeps no copy
  of the facts and its audit log records only their number
  (ha-agent-core 0.9.2 → [0.10.0](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.10.0)).
- The image installs the distro `bubblewrap` package, so the Codex CLI no
  longer shows a "could not find bubblewrap on PATH" warning in the console
  footer at every start. Read-only prompt runs keep refusing writes exactly as
  before.
- A confirmed action no longer runs a model: the core calls Home Assistant's own
  tool for each action and reports every outcome in `actions`. If any action
  fails the answer is `502 action_failed` with the same list, so the
  integration never reports "Done" for a change that did not happen. A confirmed
  action also no longer depends on the sign-in being valid. The `chat_model_write`
  option stays so stored options still load, but is no longer used, and the
  adapter's write launch mode is removed with it (ha-agent-core 0.10.0, now
  pinned at its final commit).
- A camera question asked right after the add-on restarts is retried once when
  its first run stopped during start-up, instead of failing.
- When Home Assistant refuses the token a chat read uses (a revoked token, or a
  non-administrator's token while the MCP Server requires an administrator), the
  read ends as degraded with the reason `ha-token-refused` and a message that
  names both causes and how to fix them, instead of the model guessing. In a
  chat answer shown as it is written, the text stops at the refusal and the
  notice follows it; nothing the model writes after that is shown.
- The console now follows your custom instructions and the built-in Home
  Assistant context after every restart: they are written into Codex's own
  instructions file (`/data/codex/AGENTS.md`) at each start, so a changed
  `custom_instructions` and every later update of the built-in text take effect.
  Text you added to that file yourself is kept as it is. The copy that older
  versions left in the configuration folder is renamed `AGENTS.md.previous`.

## 0.1.10

- `/api/status` publishes `ha_mcp_auth` (`ok`, `unauthorized`, `unreachable` or
  `null`): whether Home Assistant accepts the add-on's token on its MCP
  endpoint, checked at start, every five minutes and on every answer a run
  gets, so a refused token shows before the first chat. While the token is
  refused the check pauses, because Home Assistant counts each refusal as a
  failed login and can ban the add-on's address. Home Assistant 2026.10 can
  require an administrator for its Model Context Protocol Server; a
  non-administrator's token is then refused and reads as `unauthorized`. The
  log line for a refused token now names that requirement as a cause to check
  (ha-agent-core 0.9.1 → [0.9.2](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.9.2)).

## 0.1.9

- The shared core ships Express 5.3.0 with `qs` 6.16.0, which fixes
  [GHSA-w7fw-mjwx-w883](https://github.com/advisories/GHSA-w7fw-mjwx-w883),
  [GHSA-4mjr-xmp4-gh2g](https://github.com/advisories/GHSA-4mjr-xmp4-gh2g) and
  [GHSA-x5fp-wj9c-mxmx](https://github.com/advisories/GHSA-x5fp-wj9c-mxmx).
  The add-on was not exposed: no request's query string or body is parsed by
  `qs`. The dashboard screenshot helper uses `playwright-core` 1.64.1
  (ha-agent-core 0.9.0 → [0.9.1](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.9.1)).
- Codex CLI 0.161.0 → 0.162.1
  ([0.162.0](https://github.com/openai/codex/releases/tag/rust-v0.162.0),
  [0.162.1](https://github.com/openai/codex/releases/tag/rust-v0.162.1)).
  With **Auto-Update** on, an installed add-on already moves its CLI at start;
  this is the version a fresh install begins with.
- Node.js 26.11.1 → [26.12.0](https://github.com/nodejs/node/releases/tag/v26.12.0).

## 0.1.8

- When OpenAI no longer accepts the add-on's sign-in, a request now says so
  instead of failing as a passing model error. It is not retried, its reason is
  `auth-expired`, and a request that would change something is answered
  `503 auth_expired`. `/api/status` publishes `auth` — `ok`, `expired` or
  `unknown`, and since when — kept across restarts, so the integration can ask
  you to sign in again without running a request first. See
  [When the sign-in stops working](DOCS.md#when-the-sign-in-stops-working)
  (ha-agent-core 0.8.2 → [0.9.0](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.9.0)).
- A degraded answer names the reason its run failed (`reason`).
- A request that failed after a retry is logged with how each earlier attempt
  ended.

## 0.1.7

- Ask to switch a device by its name on Home Assistant 2026.10 and it switches
  again. Home Assistant 2026.10 changed how it reports a device lookup, and every
  such request was answered as if the device did not exist
  (ha-agent-core 0.8.1 → [0.8.2](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.8.2)).
- The shared core now ships `proxy-addr` 2.0.8, which fixes
  [GHSA-jqcg-44mw-7w3h](https://github.com/advisories/GHSA-jqcg-44mw-7w3h).
  The add-on was not exposed: it never trusts a proxy for client addresses.
- The dashboard screenshot helper uses `playwright-core` 1.64.0 (was 1.63.0).
- Codex CLI 0.159.3 → 0.161.0
  ([0.160.0](https://github.com/openai/codex/releases/tag/rust-v0.160.0),
  [0.160.1](https://github.com/openai/codex/releases/tag/rust-v0.160.1),
  [0.161.0](https://github.com/openai/codex/releases/tag/rust-v0.161.0)).
  With **Auto-Update** on, an installed add-on already moves its CLI at start;
  this is the version a fresh install begins with.
- Node.js 26.10.0 → 26.11.1
  ([26.11.0](https://github.com/nodejs/node/releases/tag/v26.11.0),
  [26.11.1](https://github.com/nodejs/node/releases/tag/v26.11.1)).

## 0.1.6

- Ask to switch a device by its name — "turn off the hallway lamp" — and the
  device you named is the one that switches. Home Assistant 2026.9 lists exposed
  devices in the live context by name and area, without their entity ids, so such
  a request was refused for want of an id. Home Assistant is now asked which
  exposed device the name means; a name it does not know, or one that could mean
  several devices, is answered with that instead of a guess
  (ha-agent-core 0.7.8 → [0.8.1](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.8.1)).
- The add-on says which release of its shared core it runs: in the log line when
  the console starts, and as `core_version` and `core_commit` in `/api/status`.
- A background task of the add-on (usage upkeep, alerts, monitoring, the digest)
  that stops says so in the add-on log at once, with the exit status of the task
  and of its log reader, instead of ending without a trace.
- A restart of the add-on's service no longer leaves a second copy of the
  background tasks running beside the new ones.
- Codex CLI 0.156.1 → 0.159.3
  ([0.157.0](https://github.com/openai/codex/releases/tag/rust-v0.157.0),
  [0.157.1](https://github.com/openai/codex/releases/tag/rust-v0.157.1),
  [0.158.0](https://github.com/openai/codex/releases/tag/rust-v0.158.0),
  [0.159.0](https://github.com/openai/codex/releases/tag/rust-v0.159.0),
  [0.159.1](https://github.com/openai/codex/releases/tag/rust-v0.159.1),
  [0.159.2](https://github.com/openai/codex/releases/tag/rust-v0.159.2),
  [0.159.3](https://github.com/openai/codex/releases/tag/rust-v0.159.3)).
  With **Auto-Update** on, an installed add-on already moves its CLI at start;
  this is the version a fresh install begins with.
- Debian base image 9.4.0 → 9.5.0
  ([release notes](https://github.com/hassio-addons/app-debian-base/releases/tag/v9.5.0)).
- yq 4.53.6 → 4.54.1
  ([release notes](https://github.com/mikefarah/yq/releases/tag/v4.54.1)).
- Playwright MCP 0.0.82 → 0.0.83
  ([release notes](https://github.com/microsoft/playwright-mcp/releases/tag/v0.0.83)).

## 0.1.5

- Ask for an answer in a format of your own — "emoji only, nothing else" — and
  the answer still arrives. Codex is now held to the full shape of the answer on
  every request, so whatever format the question asks for, the reply stays
  something the integration can read; before, such a request could end in a
  model error instead (ha-agent-core 0.7.7 →
  [0.7.8](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.7.8)).

## 0.1.4

- A streamed answer with an emoji in it arrives whole. The answer is sent in
  pieces, and a cut could fall between the two halves of a character outside the
  Basic Multilingual Plane — an emoji, and much of the world's script beyond it.
  Neither half is text, so a strict client rejected the piece and lost the answer.
  A cut now never splits a character, and the same holds where a length cap trims
  the stored conversation history or an error message
  (ha-agent-core 0.7.6 → [0.7.7](https://github.com/LayerTM/ha-agent-core/releases/tag/v0.7.7)).
- Codex CLI 0.155.0 → 0.156.1
  ([0.155.1](https://github.com/openai/codex/releases/tag/rust-v0.155.1),
  [0.156.0](https://github.com/openai/codex/releases/tag/rust-v0.156.0),
  [0.156.1](https://github.com/openai/codex/releases/tag/rust-v0.156.1)).
  With **Auto-Update** on, an installed add-on already moves its CLI at start;
  this is the version a fresh install begins with.
- Node.js 26.9.0 → 26.10.0
  ([release notes](https://github.com/nodejs/node/releases/tag/v26.10.0)).
- Playwright MCP 0.0.81 → 0.0.82
  ([release notes](https://github.com/microsoft/playwright-mcp/releases/tag/v0.0.82)).

## 0.1.3

- Ask the assistant about your home and it answers with your home. Home Assistant
  publishes each tool under the name of the API it comes from — `intent__HassTurnOn`,
  `homeassistant__GetLiveContext` — and the add-on predicted that spelling itself, in
  the filter it passed to the run and again when it matched an incoming call. The
  filter matched nothing, so the assistant was offered no Home Assistant tool at all
  and answered from nothing. Both places now take the name from the one function that
  states the rule, and a run records the full published name beside the short one.
- A question that asks for an action or an automation is answered instead of refused.
  The model behind this CLI accepts a structured answer only when every object in it
  is closed, while an intent's data and an automation block are open by nature; the
  add-on now says so before the run, and the shipped core reads that declaration.
- A run that goes wrong says why. A refused credential is written down instead of
  looking like an engine that simply called nothing, and the record of a run names
  what it actually did.
- The token of a question run is no longer passed on the command line, so it cannot
  appear in a process listing.
- Polish: every quoted phrase closes with a Polish quotation mark, not an ASCII one.

## 0.1.2

- Ask the add-on a question and it answers. In 0.1.1 only the first question of
  a session reached the assistant: the Codex CLI records which directory it has
  been asked to trust in a configuration file of its own, the add-on keeps
  question runs in a home of their own so they read none of your instructions,
  and the check that enforced that refused to start a run once the CLI had
  written that file. Every question after the first failed. The check now knows
  the difference between an instructions file, which still stops a run, and the
  CLI's own configuration, which is cleared before each run.

## 0.1.1

- The Codex CLI is on `PATH` in a shell tab. In 0.1.0 a tab answered
  `codex: command not found`: a tab is a login shell, which rebuilds `PATH` from
  scratch and threw away the directory the add-on installs the CLI into. The
  add-on now declares that directory once and gives it to every shell it opens,
  so `codex`, `codex login` and `update-codex` all work in a tab.
- The documentation says what turns `/api/status`'s `ready` true: a completed
  `codex login`, or an **API Key** in the options.

## 0.1.0

First version of the add-on.

**The console**

- The Codex CLI itself, in a browser tab: your own sign-in, your own model, and the
  skills, plugins and MCP servers you install, kept in `/data` across add-on updates.
- Sign in from the console with ChatGPT (`codex login`), or set an API key in the
  add-on options.
- Tabs — the Codex session alongside any number of shell tabs — a clipboard that works
  over plain HTTP, drag-and-drop and camera attachments, a searchable scrollback, a
  quick-prompt menu that inserts text instead of running it, and a touch key bar on
  phones. The session lives in tmux, so closing the browser does not end it.
- Home Assistant is already wired up: `ha`, `ha-state`, `ha-check`, `ha-shot`,
  `ha-audit`, `hass-cli`, `yq`, a Playwright browser and a bundled Home Assistant skill
  pack, with your configuration directory as the working directory.
- The CLI updates from the console (⬆ or `update-codex`), optionally at every start.
- Optional remote control: drive the same session from the ChatGPT mobile app.

**Chat from Assist**

- A prompt API for the companion integration, on an internal port, with a bearer token
  the add-on generates and hands over through Supervisor discovery.
- A request runs a fresh Codex with no shell, no web search and none of your own
  configuration, in a read-only sandbox that refuses a file write, in an empty private
  directory removed with the run. It may call only the Home Assistant tools that request
  allows, and only for entities you have exposed to Assist.
- An action is proposed first and carried out only after you confirm it, from the
  validated request rather than from the original message.
- Every Home Assistant call a request makes is written to the audit log (`ha-audit`)
  with its arguments, where the call passes rather than by the agent itself; a call that
  failed is marked `(failed)`, and one still unanswered when the add-on stops is settled
  instead of vanishing. **Known limit:** a failure of the write to that log — a full or
  read-only `/data` — is not detected, so an action can happen with no line and nothing
  saying so.
- The chat can use its own models, including a faster one for voice answers and one for
  camera snapshots.

**Alerts and reports, without a model**

- Opt-in deterministic alerts: water leak, an opening left open at night, low battery,
  temperature or humidity out of band, high CO2, and a watched device going offline.
  Fixed rules, no Codex call, no plan usage, no prompt-injection surface. Quiet hours
  hold back the non-critical ones; a leak and a watched device going offline are always
  sent.
- Optional proactive monitoring and a morning digest, which do use the CLI.

**Accounting**

- Usage is reported per day and per model. This CLI reports no cost anywhere, so the
  add-on publishes none and enforces no daily budget.
- Uploaded files and session transcripts are deleted after their retention period (14
  and 30 days by default; 0 keeps them). What they counted stays counted after they are
  gone.

**Where the rest comes from**

- The console, the prompt server and the background loops come from the `ha-agent-core`
  release pinned in `core/core.lock.json`. Its digest is verified before the archive is
  unpacked into the image.
