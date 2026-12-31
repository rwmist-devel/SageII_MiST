#!/bin/bash
# Writes the projects and the PLLs of the four boards (boards/<board>/): 84 MHz, the same 7.5 ns later, and 25.2 MHz
set -e
cd "$(dirname "$0")/.."
python3 tools/mkboards.py . sage2 sage2_mist_top sage2.sdc "42/25|28/9" "42/25|28/9@7500" "63/125|14/15"
