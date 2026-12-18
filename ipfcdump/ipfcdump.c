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
/* Dumps the structure of an OS/2 IPF help file
*/

#include <stdlib.h>
#include "ipfcdump.h"

static int parseFile( char * );

int main( int argc, char **argv )
{
    if( argc < 2 ) {
        puts( "Usage: ipfcdump filename\n" );
        return( EXIT_FAILURE );
    }
    return parseFile( argv[1] );
}
/*****************************************************************************/
static int parseFile( char *filename )
{
    FILE *in = fopen( filename, "rb" );
    //FILE *out = stdout;
    FILE *out = fopen( "ipfcdump.txt", "w" );
    if( in ) {
        fprintf( out, "File name: %s\n", filename );
        readHeader( in, out );
        readExtFiles( in, out );
        readStrings( in, out );
        readNLS( in, out );
        readFonts( in, out );
        readControls( in, out );
        readTOC( in, out );
        readDictionary( in, out );
        readGNames( in, out );
        readPanels( in, out );
        readCells( in, out );
        readBitMaps( in, out );
        readIndex( in, out );
        readIcmdIndex( in, out );
        readFTS( in, out );
        readChildPages( in, out );
        if( Vocabulary != NULL ) {  //free Vocabulary strings
            unsigned int count;
            for( count = 0; count < Hdr.dictCount; count++ )
                free( Vocabulary[ count ] );
            free( Vocabulary );
        }
        fclose( out );
        fclose( in );
        return( EXIT_SUCCESS );
    }
    else {
        fprintf(stderr, "Cannot open %s\n\a", filename);
        return( EXIT_FAILURE );
    }
}
/*****************************************************************************/
size_t readDictString(FILE *in, wchar_t *buffer)
{
    char    temp[ STRING_MAX_LEN ];
    size_t  length = fgetc( in ) - 1;
    fread( temp, sizeof( char ), length, in );
    temp[ length ] = '\0';
    length = mbstowcs( buffer, temp, WSTRING_MAX_LEN );
    return( length + 1 );
}
