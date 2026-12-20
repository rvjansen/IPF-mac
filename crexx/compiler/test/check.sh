#!/bin/sh
set -eu
build=macos/build
work=$build/compiler/test
mkdir -p "$work/reference"
# Bound reference runs, including the regression for :isyn lexer progress.
reference() {
    python3 -c 'import subprocess,sys; subprocess.run(sys.argv[1:], check=True, timeout=15)' "$build/bin/ipfc" -q "$@"
}
set --
for source in crexx/compiler/test/*.ipf macos/test/pos/pos1.ipf macos/test/pos/pos2.ipf macos/test/pos/pos9.ipf macos/test/pos/pos10.ipf
do
    name=$(basename "$source" .ipf).inf
    reference -i "$source" "$work/reference/$name"
    "$build/bin/rxipfc" "$source" "$work/$name"
    cmp "$work/reference/$name" "$work/$name"
    echo "$name matches ipfc byte for byte"
    set -- "$@" "$work/$name"
done
"$build/reference-read" "$@"
"$build/crexx-read" "$@"

# A parse error must leave an existing destination intact.
reject() {
    printf '%s\n' "$@" > "$work/invalid.ipf"
    printf 'unchanged\n' > "$work/previous.inf"
    if "$build/bin/rxipfc" "$work/invalid.ipf" "$work/previous.inf" > "$work/error.txt" 2>&1; then
        echo 'Accepted invalid IPF' >&2
        exit 1
    fi
    grep '^rxipfc line' "$work/error.txt"
    printf 'unchanged\n' | cmp - "$work/previous.inf"
}
reject ':userdoc.' ':h1.No end' ':p.Text'
reject ':userdoc.' ':h1.Unknown' ':p.&unknown.' ':euserdoc.'
reject ':userdoc.' ':h1.Test' ':artwork name=x.' ':euserdoc.'
reject ':userdoc.' ':h1 res=1.Test' ':p.Text' ':h1 res=1.Again' ':euserdoc.'
reject ':userdoc.' ':h1.Broken' ':p.:link res=404.Missing:elink.' ':euserdoc.'
reject ':userdoc.' ':h1.Test' ':p.Text' ':lm margin=oops.' ':euserdoc.'
reject ':userdoc.' ':h1.Test' ':p.Text' '.im not_present.ipf' ':euserdoc.'
reject ':userdoc.' ':h1 hide.Hidden' ':p.Text' ':euserdoc.'
reject ':userdoc.' ':h1.Table' ":table cols='0'." ':etable.' ':euserdoc.'

for source in crexx/compiler/test/links.ipf crexx/compiler/test/synonyms.ipf; do
    name=$(basename "$source" .ipf).hlp
    reference "$source" "$work/reference/$name"
    "$build/bin/rxipfc" "$source" "$work/$name"
    cmp "$work/reference/$name" "$work/$name"
done

# Compare the actual rendered blocks and decompressed pixels when valid
# compilers choose different dictionaries, control sequences or compression.
export INF_STRICT=1
for i in 3 4 5 6 7 8; do
    set --
    if test "$i" = 5; then set -- --cp850; fi
    "$build/bin/rxipfc" "macos/test/pos/pos$i.ipf" "$work/pos$i.inf" "$@"
    "$build/compare" "$build/books/pos$i.inf" "$work/pos$i.inf"
done
(cd macos && build/bin/ipfc -q -i viewer/Sample.ipf build/compiler/test/reference/Sample.inf)
sample="$build/infviewer-crexx.app/Contents/Resources/Sample.inf"
"$build/compare" "$work/reference/Sample.inf" "$sample"
"$build/reference-read" "$work"/pos*.inf "$sample"
"$build/crexx-read" "$work"/pos*.inf "$sample"

# Recovered projects should be compilable without relying on the original art.
folder=$(mktemp -d "$work/recovery.XXXXXX")
"$build/bin/inf2ipf" "$sample" "$folder/book"
"$build/bin/rxipfc" "$folder/book/book.ipf" "$folder/recompiled.inf"
"$build/compare" "$sample" "$folder/recompiled.inf"

# Exercise local dictionary overflow and shared words across cell boundaries.
awk 'BEGIN {
    print ":userdoc.\n:title.Multiple cells\n:h1 res=1.Large"
    for (i=1;i<=600;i++) print ":p.Shared word" i
    print ":h1 res=2.Small\n:p.Shared word1\n:euserdoc."
}' > "$work/large.ipf"
reference -i "$work/large.ipf" "$work/reference/large.inf"
"$build/bin/rxipfc" "$work/large.ipf" "$work/large.inf"
"$build/compare" "$work/reference/large.inf" "$work/large.inf"
"$build/crexx-read" "$work/large.inf"

for profile in enUSUTF8 en_US437 en_US; do
    source=crexx/compiler/test/profiles/legacy.ipf
    if test "$profile" = enUSUTF8; then source=crexx/compiler/test/profiles/unicode.ipf; fi
    reference -i -l "$profile" "$source" "$work/reference/$profile.inf"
    "$build/bin/rxipfc" -q -i -l "$profile" "$source" "$work/$profile.inf"
    "$build/compare" "$work/reference/$profile.inf" "$work/$profile.inf"
    "$build/crexx-read" "$work/$profile.inf"
done
