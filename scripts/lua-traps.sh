#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Lua patterns that never do what they say. "x and nil or y" and "x and false or y" always give y, because nil and
# false are false in Lua: write "if x then v = nil else v = y end" or compare directly. Comments are not checked.
# Usage: scripts/lua-traps.sh [path ...] (default: Braindead4Ever spec)
set -uo pipefail
paths=("$@")
((${#paths[@]})) || paths=(Braindead4Ever spec)
if grep -rnE --include='*.lua' '^[^-]*[[:space:]]and[[:space:]]+(nil|false)[[:space:]]+or[[:space:]]' "${paths[@]}"; then
	echo "lua-traps: \"and nil or\" and \"and false or\" always give the value after \"or\""
	exit 1
fi
