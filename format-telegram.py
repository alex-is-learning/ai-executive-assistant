#!/usr/bin/env python3
"""ai-executive-assistant — brief markdown -> Telegram HTML (parse_mode=HTML).

Converts the fixed brief markdown shape (see README.md "Brief format") into
Telegram-flavoured HTML: bold section headers with emoji, numbered item
lines (`<n>. text` → bold number + text, where <n> is the item's stable
ledger id, not a per-brief sequence), bullet dots (the "- none" empty-section
placeholder only), italic coverage footer, markdown links/bold turned into
<a>/<b> tags.
HTML-escapes (& < >) BEFORE applying any formatting, so raw text content is
always safe and the tags added afterwards are never re-escaped.

Every output line is independently tag-balanced (no tag spans a newline),
so callers can chunk the result on line boundaries without ever splitting
an open tag.

Usage: python3 format-telegram.py <brief-file>
Prints the formatted HTML to stdout. Stdlib only.
"""
import re
import sys

HEADER_MAP = {
    "About to drop": "⚠️ About to drop",
    "Needs a decision": "\U0001f914 Needs a decision",
    "Handled / watching": "✅ Handled / watching",
}

LINK_RE = re.compile(r"\[([^\]]+)\]\(([^)]+)\)")
BOLD_RE = re.compile(r"\*\*(.+?)\*\*")
NUM_RE = re.compile(r"^(\d+)\.\s+(.*)$")


def escape_html(text):
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def apply_inline(text):
    text = LINK_RE.sub(r'<a href="\2">\1</a>', text)
    text = BOLD_RE.sub(r"<b>\1</b>", text)
    return text


def format_brief(md_text):
    out_lines = []
    in_footer = False

    for raw_line in md_text.splitlines():
        line = raw_line.rstrip("\n")
        stripped = line.strip()

        if stripped == "---":
            in_footer = True
            continue

        if in_footer:
            if stripped == "":
                continue
            out_lines.append(f"<i>{apply_inline(escape_html(stripped))}</i>")
            continue

        if line.startswith("# "):
            content = escape_html(line[2:].strip())
            out_lines.append(f"<b>\U0001f5de {content}</b>")
            continue

        if line.startswith("## "):
            title = line[3:].strip()
            mapped = HEADER_MAP.get(title, escape_html(title))
            out_lines.append(f"<b>{mapped}</b>")
            continue

        num_match = NUM_RE.match(line)
        if num_match:
            n, rest = num_match.group(1), num_match.group(2)
            content = apply_inline(escape_html(rest))
            out_lines.append(f"<b>{n}.</b> {content}")
            continue

        if line.startswith("- "):
            content = apply_inline(escape_html(line[2:]))
            out_lines.append(f"• {content}")
            continue

        out_lines.append(apply_inline(escape_html(line)))

    return "\n".join(out_lines)


def main():
    if len(sys.argv) != 2:
        print("usage: format-telegram.py <brief-file>", file=sys.stderr)
        sys.exit(1)

    with open(sys.argv[1], "r", encoding="utf-8") as f:
        md_text = f.read()

    sys.stdout.write(format_brief(md_text))


if __name__ == "__main__":
    main()
