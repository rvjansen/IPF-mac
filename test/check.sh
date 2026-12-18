#!/bin/sh
# Modified for native macOS support on 2026-12-18.
# Portions Copyright (c) 1983-2002 Sybase, Inc.  All Rights Reserved.
#
# This file contains Original Code and/or Modifications of Original Code as
# defined in and that are subject to the Sybase Open Watcom Public License
# version 1.0 (the 'License').  You may not use this file except in compliance
# with the License.  BY USING THIS FILE YOU AGREE TO ALL TERMS AND CONDITIONS OF
# THE LICENSE.  A copy of the License is provided with the Original Code and
# Modifications, and is also available at www.sybase.com/developer/opensource.
#
# The Original Code and all software distributed under the License are
# distributed on an 'AS IS' basis, WITHOUT WARRANTY OF ANY KIND, EITHER EXPRESS
# OR IMPLIED, AND SYBASE AND ALL CONTRIBUTORS HEREBY DISCLAIM ALL SUCH
# WARRANTIES, INCLUDING WITHOUT LIMITATION, ANY WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE, QUIET ENJOYMENT OR NON-INFRINGEMENT.  Please
# see the License for the specific language governing rights and limitations
# under the License.
set -eu
unset WIPFC WIPFC_LEGACY
export IPFCARTWORK="$PWD/test/pos:$PWD/test/neg" IPFCIMBED="$PWD/test/pos:$PWD/test/neg"
root=$PWD
work=$(mktemp -d "$root/build/test.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
compiler=$root/build/bin/wipfc
for i in 1 2 3 4 5 6 7 8 9 10; do
    "$compiler" -q -i "$root/test/pos/pos$i.ipf" "pos$i.inf"
    file "pos$i.inf" | grep -q 'OS/2 INF'
    "$root/build/ipfcdump" "pos$i.inf"
    grep -q 'INF format' ipfcdump.txt
    grep -q 'Child Pages Table' ipfcdump.txt
done
for i in 0 1 2 3 4; do
    file "btmp000$i.bmp" | grep -q 'PC bitmap'
done
echo '10 positive fixtures parsed, 5 bitmaps extracted'
for i in 1 2 3 4 5 6 7 8 9 10; do
    status=0
    "$compiler" -q -i "$root/test/neg/neg$i.ipf" "neg$i.inf" >log || status=$?
    case $i in
        4|5|10) test "$status" = 0 && grep -q Warning log || exit 1 ;;
        *) test "$status" = 1 && grep -q 'Fatal Error' log || exit 1 ;;
    esac
done
echo '10 negative fixtures produced expected diagnostics'
printf ':userdoc.\n:title.Café\n:h1 res=1.Hello\n:p.Café\n:euserdoc.\n' > 'café test.ipf'
"$compiler" -q -i 'café test.ipf' sample.inf
LC_ALL=C grep -aq "$(printf 'Caf\202')" sample.inf
for pair in en_US:850 fr_FR:437 ja_JA:932; do
    sed 's/Café/日本語/g' 'café test.ipf' > japanese.ipf
    case $pair in ja*) src=japanese.ipf ;; *) src='café test.ipf' ;; esac
    iconv -f UTF-8 -t "CP${pair#*:}" "$src" > legacy.ipf
    "$compiler" -q -i -l "${pair%:*}" "$src" a.inf
    "$compiler" -q -i -l "${pair%:*}" legacy.ipf b.inf
    cmp a.inf b.inf
done
"$compiler" -q -l enUSUTF8 'café test.ipf' test.hlp
file test.hlp | grep -q 'OS/2 HLP'
echo 'UTF-8, CP850, CP437, CP932 and HLP checks passed'

for i in 1 2 3 4 5 6 7 8 9 10; do
    "$root/build/bin/inf2ipf" "pos$i.inf" "source $i" >/dev/null
    (cd "source $i" && "$compiler" -q -i book.ipf)
    "$root/build/compare" "pos$i.inf" "source $i/book.inf"
done
if "$root/build/bin/inf2ipf" pos1.inf "source 1" 2>/dev/null; then
    echo "Exporter accepted an existing output directory" >&2
    exit 1
fi
echo '10 INF to IPF round trips passed'
