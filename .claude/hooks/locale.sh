#!/usr/bin/env bash
# PostToolUse: every locale key the code names exists, and every key has a comment above it.
f="$(jq -r '.tool_input.file_path // empty')"
case "$f" in *.lua|*/locale/en/Bezierio.cfg) ;; *) exit 0 ;; esac
cd "$CLAUDE_PROJECT_DIR" || exit 0
{ python3 tests/lint/locale_keys.py &&
  awk '/^[^;#[ ].*=/ && prev !~ /^;/ {print FILENAME":"FNR": key has no comment above it: "$0; bad=1} {prev=$0} END{exit bad}' locale/en/Bezierio.cfg
} >&2 || exit 2
