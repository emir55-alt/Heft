#!/bin/zsh
# Headless-Test: zsh test-lauf.sh <modus> [Bildordner]; Wegwerf-Tresor, Fenster unsichtbar. Modus "hell" ohne -hell NO.
cd "${0:a:h}"
M=$1; O=${2:-$(mktemp -d)}; mkdir -p "$O/$M"; V=$(mktemp -d)
EXTRA=(-hell NO); [[ $M == hell ]] && EXTRA=()
HEFT_TEST=$M HEFT_ROOT=$V HEFT_OUT=$O/$M Heft.app/Contents/MacOS/heft -sprache de $EXTRA 2>&1 | tail -${TAILN:-40}
echo "Bilder: $O/$M"; rm -rf $V
