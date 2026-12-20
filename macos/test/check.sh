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
root=$PWD
work=$(mktemp -d "$root/build/test.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
for i in 1 2 3 4 5 6 7 8 9 10; do
    cp "$root/build/books/pos$i.inf" .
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
    "$root/build/bin/inf2ipf" "pos$i.inf" "source $i" >/dev/null
    (cd "source $i" && "$root/build/bin/rxipfc" book.ipf book.inf)
    "$root/build/compare" "pos$i.inf" "source $i/book.inf"
done
if "$root/build/bin/inf2ipf" pos1.inf "source 1" 2>/dev/null; then
    echo "Exporter accepted an existing output directory" >&2
    exit 1
fi
echo '10 INF to IPF round trips passed'

# rxipfc accepts the .nameit definition in fixture 5 and rejects the rest.
"$root/build/bin/rxipfc" "$root/test/neg/neg5.ipf" neg5.inf
for i in 1 2 3 4 6 7 8 9 10; do
    if "$root/build/bin/rxipfc" "$root/test/neg/neg$i.ipf" "neg$i.inf" >log 2>&1; then
        echo "Unexpected success for neg$i.ipf" >&2
        exit 1
    fi
    grep -q '^rxipfc line' log
done
echo '10 diagnostic fixtures checked'
