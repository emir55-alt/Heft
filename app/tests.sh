#!/bin/zsh
# tests.sh <app> <ordner> <modi...>: je Modus eigener Wegwerf-Tresor, höchstens 4 gleichzeitig
app=$1; o=$2; shift 2; mkdir -p $o
eins() { local V=$o/$1; mkdir -p $V/t $V/out; local z=$SECONDS x=(-sprache de -hell NO); [[ $1 == hell ]] && x=(-sprache de); [[ $1 == sprache ]] && x=(-hell NO); HEFT_TEST=$1 HEFT_ROOT=$V/t HEFT_OUT=$V/out timeout $([[ $1 == (tempo|fehler) ]] && echo 110 || echo 55) $app/Contents/MacOS/heft $x > $V/log.txt 2>&1; echo "$1: exit $? OK $(grep -c '^OK' $V/log.txt) FEHLER $(grep -c '^FEHLER' $V/log.txt) $((SECONDS-z))s"; grep '^FEHLER' $V/log.txt | sed "s/^/    /"; }
for m in $@; do while (( $(jobs -r | wc -l) >= 4 )); do sleep 0.2; done; eins $m & done; wait
