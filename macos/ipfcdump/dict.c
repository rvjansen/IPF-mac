/* Modified for native macOS support on 2026-12-18.
Portions Copyright (c) 1983-2002 Sybase, Inc.  All Rights Reserved.

This file contains Original Code and/or Modifications of Original Code as
defined in and that are subject to the Sybase Open Watcom Public License
version 1.0 (the 'License').  You may not use this file except in compliance
with the License.  BY USING THIS FILE YOU AGREE TO ALL TERMS AND CONDITIONS OF
THE LICENSE.  A copy of the License is provided with the Original Code and
Modifications, and is also available at www.sybase.com/developer/opensource.

The Original Code and all software distributed under the License are
distributed on an 'AS IS' basis, WITHOUT WARRANTY OF ANY KIND, EITHER EXPRESS
OR IMPLIED, AND SYBASE AND ALL CONTRIBUTORS HEREBY DISCLAIM ALL SUCH
WARRANTIES, INCLUDING WITHOUT LIMITATION, ANY WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE, QUIET ENJOYMENT OR NON-INFRINGEMENT.  Please
see the License for the specific language governing rights and limitations
under the License. */
// Dump the dictionary

#include <string.h>
#include <stdlib.h>
#include "ipfcdump.h"

wchar_t **Vocabulary;

void readDictionary( FILE *in, FILE *out )
{
Vocabulary = calloc( Hdr.dictCount, sizeof( wchar_t * ) );
if( Vocabulary != NULL ) {
    size_t count1;
    size_t size;
    wchar_t text[ WSTRING_MAX_LEN ];
    fputs( "\nDictionary (vocabulary list)\n", out );
    fseek( in, Hdr.dictOffset, SEEK_SET );
    for( count1 = 0; count1 < Hdr.dictCount; count1++ ) {
        size = readDictString( in, text );
        fprintf( out, "  %4.4x (%5d): (%2.2x, %2.2hu) [%ls]\n", count1, count1, size, size, text );
        Vocabulary[ count1 ] = calloc( size, sizeof( wchar_t ) );
        if (Vocabulary[ count1 ] == NULL)
            exit( EXIT_FAILURE );
        memcpy( Vocabulary[ count1 ], text, ( size - 1 ) * sizeof( wchar_t ) );
        }
    }
}
