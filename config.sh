#!/bin/zsh
# ai-executive-assistant — configuration.
#
# Copy nothing, edit in place. This file is committed with generic defaults so the
# repo is runnable-shaped out of the box; change the values to point at your own
# principal and MCP server. Secrets never live here — see CONFIG_DIR below.

# The name of the person whose accounts the watcher reads. Used in the watcher
# prompt (and, when Beeper context is on, to find the right chat).
PRINCIPAL_NAME="${PRINCIPAL_NAME:-Principal}"

# The Google Workspace MCP server providing read-only Gmail + Calendar access to
# that person's account. Tool names are derived as mcp__${WORKSPACE_MCP}__*.
WORKSPACE_MCP="${WORKSPACE_MCP:-workspace-principal}"

# Where Telegram credentials live. Outside the repo, always. Written by
# ./setup-telegram.sh with chmod 600.
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/ai-ea}"

# Model for the headless watcher run.
MODEL="${MODEL:-sonnet}"

# Read-only Beeper/WhatsApp context step. Set to 0 to drop it entirely — the
# watcher then reports whatsapp="unavailable" and the gate's noon relaxation
# (see README) is what lets the push proceed.
BEEPER_CONTEXT="${BEEPER_CONTEXT:-1}"

# Hard timeout for one gather, in seconds.
TIMEOUT_S="${TIMEOUT_S:-600}"

# Where the watcher's own stdout/stderr goes (the noisy log; runs.log is the
# one-line-per-decision log).
RUN_LOG="${RUN_LOG:-$HOME/Library/Logs/ai-ea.log}"
