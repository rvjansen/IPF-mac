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
/****************************************************************************
*
*                            Open Watcom Project
*
*    Portions Copyright (c) 1983-2002 Sybase, Inc. All Rights Reserved.
*
*  ========================================================================
*
*    This file contains Original Code and/or Modifications of Original
*    Code as defined in and that are subject to the Sybase Open Watcom
*    Public License version 1.0 (the 'License'). You may not use this file
*    except in compliance with the License. BY USING THIS FILE YOU AGREE TO
*    ALL TERMS AND CONDITIONS OF THE LICENSE. A copy of the License is
*    provided with the Original Code and Modifications, and is also
*    available at www.sybase.com/developer/opensource.
*
*    The Original Code and all software distributed under the License are
*    distributed on an 'AS IS' basis, WITHOUT WARRANTY OF ANY KIND, EITHER
*    EXPRESS OR IMPLIED, AND SYBASE AND ALL CONTRIBUTORS HEREBY DISCLAIM
*    ALL SUCH WARRANTIES, INCLUDING WITHOUT LIMITATION, ANY WARRANTIES OF
*    MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, QUIET ENJOYMENT OR
*    NON-INFRINGEMENT. Please see the License for the specific language
*    governing rights and limitations under the License.
*
*  ========================================================================
*
* Description:  IPF Input file reader
*
****************************************************************************/
#include "encoding.hpp"
#include "ipffile.hpp"
#include "errors.hpp"
#include "util.hpp"
#include <cstdlib>
#include <memory>
IpfFile::IpfFile( const std::wstring*  fname ) : IpfData(), fileName ( fname ),
    ungottenChar( WEOF ), ungotten( false )
{
    std::unique_ptr<FILE, decltype(&fclose)> file(fopen(utf8(*fname).c_str(), "rb"), fclose);
    if (!file) throw FatalIOError(ERR_OPEN, *fileName);
    contents = readText(file.get(), true);
}
/*****************************************************************************/
//Read a character
//Returns EOB if end-of-file reached
std::wint_t IpfFile::get()
{
    std::wint_t ch( 0 );
    if( ungotten ) {
        ch = ungottenChar;
        ungotten = false;
    }
    else
        ch = nextChar();
    if( ch == L'\r' )
        ch = nextChar();
    incCol();
    if( ch == L'\n' ) {
        incLine();
        resetCol();
    }
    else if( ch == WEOF ) {
        ch = EOB;
    }
    return ch;
}
/*****************************************************************************/
void IpfFile::unget( wchar_t ch )
{
    ungottenChar = ch;
    ungotten = true;
    decCol();
    if( ch == L'\n' )
        decLine();
}
/*****************************************************************************/
