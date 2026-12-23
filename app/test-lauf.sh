#!/bin/zsh
# Headless-Test: zsh test-lauf.sh <modus> [Bildordner]; Wegwerf-Tresor, Fenster unsichtbar. Modus "hell" ohne -hell NO.
cd "${0:a:h}"
M=$1; O=${2:-$(mktemp -d)}; mkdir -p "$O/$M"; V=$(mktemp -d)
EXTRA=(-sprache de -hell NO); [[ $M == hell ]] && EXTRA=(-sprache de)
[[ $M == sprache ]] && EXTRA=(-hell NO)   # sonst schriebe der Test das Startargument als Einstellung zurück
HEFT_TEST=$M HEFT_ROOT=$V HEFT_OUT=$O/$M Heft.app/Contents/MacOS/heft $EXTRA 2>&1 | tail -${TAILN:-40}
echo "Bilder: $O/$M"; rm -rf $V
