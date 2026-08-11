# ai-executive-assistant

A scheduled, read-only agent that watches one person's Gmail and Calendar, keeps a durable ledger of their open loops, and delivers a short daily brief to the human who acts on their behalf.

It is deliberately not an assistant that *does* things. It watches, remembers, and briefs. Nobody's inbox gets touched. The design bet is that most of the value in an executive-assistant role is in noticing — the bills about to bounce, the deadline nobody diarised, the third party waiting three weeks for an answer — and that noticing is the part an agent can be trusted with long before acting is.

This is the extracted engine from a live pilot. The real deployment's briefs and ledger contain a real person's financial and medical correspondence, so they're not here — see [Why there's no data in this repo](#why-theres-no-data-in-this-repo).

---

## The two ideas worth stealing

Most of this repo is plumbing. Two parts are not.

### 1. The completeness gate — never deliver on the clock

The obvious way to build a daily brief is to schedule it for 08:20 and send whatever it found. That system lies to you on its worst days: if the laptop was asleep, or Gmail errored, or one data source was unreachable, you still get a brief at 08:20, and it looks exactly like a good one. Silence and a thin brief are indistinguishable from a genuinely quiet day.

So the schedule doesn't decide delivery — completeness does. `ensure.sh` fires **hourly from 08:20 to 14:20**. Each firing:

1. Exits immediately if today is already delivered (a `state/pushed-<date>` marker).
2. Gathers — but at most once per hour (`state/gathered-<date>-<hour>`). The hourly cadence *is* the retry cadence, and each retry re-gathers so the brief is current when it finally sends.
3. Reads `briefs/BRIEF-<date>.status.json`, which the watcher writes as its own last step, and evaluates the gate:
   - `gmail: "ok"` and `calendar: "ok"` are **hard requirements**. Either failing holds the push, logs `HOLD incomplete: <field>=<value>`, and lets the next hour retry.
   - `whatsapp: "ok"` is required **before noon**. From 12:00 the gate relaxes and tolerates `"unavailable"` — but before pushing it verifies the brief actually says so, and appends the line itself if the watcher's footer somehow didn't.
4. Pushes only if the gate passes.

The property this buys: **a brief that arrives is a brief that was whole.** A late brief means something was wrong, and lateness is itself the signal. On a laptop that sleeps, launchd fires the next missed `StartCalendarInterval` slot on wake and the loop catches up without intervention.

### 2. The coverage footer — the system states its own blind spots

Every brief ends with one line, after a `---`, naming exactly what was scanned and what was not:

```
Scanned: Gmail inbox 3d (62 hits) + 8 targeted searches · calendar 14d · WhatsApp (3d)
· NOT covered: Drive, DMs on any social platform, paper mail, any account not connected
```

This exists because the failure mode of a "watching everything" assistant isn't missing something — it's the *impression* of coverage it never had. A clean brief on a bad day reads identically to a clean brief on a good one. The footer makes the boundary of the system's vision a permanent, unavoidable part of its output, and the watcher's step 8 re-derives what it actually did and corrects the footer before finishing.

Structural gaps stay in the "NOT covered" clause **even on days when nothing slipped through them** — they're properties of the system, not incidents.

---

## Safety model, and what it actually enforces

The watcher is read-only on the principal's account. Two layers claim to enforce that, and only one of them is real. This distinction was found by probing, after the first version of this document asserted something false — it's documented here rather than quietly fixed, because "my agent is sandboxed" is exactly the kind of claim that deserves a probe rather than a comment.

**What is genuinely enforced.** `run.sh` passes an exact `--allowedTools` whitelist: five read-only Workspace MCP tools (`search_gmail_messages`, `get_gmail_message_content`, `get_gmail_messages_content_batch`, `get_events`, `list_calendars`), optionally five read-only Beeper tools, plus `Read`/`Write`/`Edit`. **An MCP tool absent from that list is genuinely denied** — no send, no draft, no label, no archive, no delete, no calendar write. The principal's account really is read-only to this job.

**What makes it real is the second flag.** `--allowedTools` on its own is inert if the CLI session defaults to `bypassPermissions`, which is a common local setting. `run.sh` therefore also passes `--permission-mode default`. Without it, every tool the CLI knows about is available regardless of the whitelist, and the safety story is decoration. Verified empirically: with an allowlist of `Read` alone plus `--permission-mode default`, a non-listed MCP tool was denied.

**What is not enforced.** `--allowedTools` *unions with* the user's `~/.claude/settings.json` `permissions.allow`. If that list contains `Bash`, this run has arbitrary `Bash` no matter what the whitelist says. Closing that would mean narrowing the global setting, which affects the operator's interactive sessions too. So: the boundary around *the principal's account* holds; the boundary around *the local machine* is only as tight as the operator's own global permissions.

If you fork this, the load-bearing line is `--permission-mode default` in `run.sh`. Remove it and the rest is aspiration.

---

## Why there's no data in this repo

The live pilot's daily briefs are, by construction, a dossier: unpaid utility bills, a debt-collection escalation, health-insurance decisions, invoice and claim reference numbers, and the names and email addresses of third parties negotiating with the principal — people who never consented to appear anywhere. The ledger is worse, because it's cumulative.

So the layout makes committing that impossible rather than merely discouraged. `ledger.json`, `briefs/`, and `runs.log` are all **gitignored**. The committed examples in `examples/` are entirely invented. Credentials live in `$CONFIG_DIR/secrets.env` (chmod 600, outside the repo); `setup-telegram.sh` writes them there and never inside the working tree.

If you run this, keep it that way. A ledger of someone else's open loops is not a file you want to think carefully about before each `git push` — it's a file that should be structurally unable to reach a remote.

---

## Architecture

```
launchd (hourly 08:20–14:20)
    └─> ensure.sh          gate: skip-if-delivered → gather → evaluate → push
            ├─> run.sh     one headless `claude -p` gather, read-only allowlist
            │       └─> prompts/watcher.md
            │               reads ledger.json, scans Gmail/Calendar/WhatsApp,
            │               updates the ledger, writes the brief + status.json
            └─> push.sh    Telegram send (HTML via format-telegram.py,
                           chunked on line boundaries, plain-text fallback)

launchd (18:00)
    └─> watchdog.sh        did today actually get PUSHED? if not: notify + log
```

| File | What |
|---|---|
| `config.sh` | Principal name, MCP server name, model, secrets dir, Beeper on/off. |
| `prompts/watcher.md` | The scan prompt. Ten steps ending in the completeness self-check and `status.json`. |
| `run.sh` | One gather. Builds the allowlist, substitutes `{{TODAY}}`/`{{DAY_OF_WEEK}}`/etc. into the prompt, enforces a hard timeout. |
| `ensure.sh` | **Scheduled entry point.** The completeness gate described above. |
| `push.sh` | Telegram delivery. Exit 0 = handled (sent *or* not-configured); 1 = real failure. |
| `format-telegram.py` | Brief markdown → Telegram HTML. Stdlib only. |
| `setup-telegram.sh` | One-time interactive bot setup; auto-discovers the group `chat_id`. |
| `watchdog.sh` | Daily reliability check. Fires a macOS notification if today never delivered. |
| `install-launchd.sh` | Substitutes this repo's path into the plist templates and loads them. |
| `state/` | Gitignored markers: `pushed-<date>`, `filed-<date>`, `gathered-<date>-<hour>`. |

### The ledger

One JSON file, append-only history, three declared lanes: **money**, **deadlines**, **commitments-where-someone-is-waiting**. Nothing else is ever added, however notable it looks — a narrow scope done perfectly beats a broad scope done mostly, and the narrowness is what makes the coverage claim checkable.

Each item carries a stable integer `n` assigned once from a `next_n` counter and **never reused, renumbered, or reset** — not even after the item closes. That's what makes `"I've done 12"` unambiguous days later. It also means the numbers within any single brief are deliberately non-consecutive (`3.`, `7.`, `10.`), because they're identities, not a sequence. See `examples/ledger.example.json`.

### Two details in `push.sh` worth a look

Both are small and both were bugs first.

- **Chunking splits on line boundaries, never character offsets.** Telegram caps messages at ~4096 characters. `format-telegram.py` guarantees every output line is independently tag-balanced (no `<b>`/`<i>`/`<a>` ever spans a newline), which lets the chunker split anywhere between lines without cutting an open tag. The naive character-offset chunker sends Telegram a half-open tag and the whole message 400s.
- **`ensure.sh` can't use `push.sh`'s exit code to tell sent from skipped.** "Telegram isn't configured yet" is deliberately exit 0 — it's not an error, the system still files briefs locally. So `ensure.sh` disambiguates by reading `push.sh`'s own `runs.log` line, and writes a `filed-<date>` marker instead of `pushed-<date>`. That distinction is what stops the hourly loop re-gathering all day in file-only mode, and what lets `watchdog.sh` apply the right check for each mode.

---

## Running it

Requires: macOS (launchd + `osascript`), [Claude Code](https://claude.com/claude-code) on `PATH`, a Google Workspace MCP server with read-only access to the principal's account, and `python3`. Beeper is optional (`BEEPER_CONTEXT=0`).

```sh
# 1. Point it at your principal and MCP server.
$EDITOR config.sh

# 2. One gather, no gate, no push — the debug path.
./run.sh

# 3. One full ensure cycle.
./ensure.sh

# 4. Telegram delivery (optional; without it, briefs are filed locally).
./setup-telegram.sh

# 5. Schedule both jobs.
./install-launchd.sh
```

Test-only overrides, never used by the scheduled job:

```sh
SKIP_GATHER=1 ./ensure.sh                        # evaluate the gate against today's existing brief
ENSURE_HOUR_OVERRIDE=13 ./ensure.sh              # exercise the noon relaxation branch on demand
SKIP_GATHER=1 ENSURE_HOUR_OVERRIDE=13 ./ensure.sh
WATCHDOG_DATE=2026-01-20 ./watchdog.sh           # prove the failure path fires without waiting for a real miss
```

## Licence

MIT.
