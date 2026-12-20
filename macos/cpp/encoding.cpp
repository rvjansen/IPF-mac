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
#include "encoding.hpp"
#include "errors.hpp"
#include <iconv.h>
#include <codecvt>
#include <locale>
#include <cstdlib>
#include <cstring>
#include <stdexcept>

static std::string encoding = "CP850";

void selectEncoding(int page)
{
    encoding = page ? "CP" + std::to_string(page) : "UTF-8";
}

static std::string convert(std::string input, const char *from, const char *to)
{
    if (input.empty()) return {};
    std::string result(input.size() * 4, '\0');
    iconv_t cd = iconv_open(to, from);
    if (cd == (iconv_t)-1) throw FatalError(ERR_T_CONV);
    char *src = &input[0], *dest = &result[0];
    size_t left = input.size(), space = result.size();
    size_t failures = iconv(cd, &src, &left, &dest, &space);
    iconv_close(cd);
    if (failures || left) throw FatalError(ERR_T_CONV);
    result.resize(result.size() - space);
    return result;
}

std::wstring readText(std::FILE *file, bool source)
{
    std::string bytes;
    char block[8192];
    while (size_t n = std::fread(block, 1, sizeof block, file))
        bytes.append(block, n);
    if (std::ferror(file)) throw FatalError(ERR_READ);
    std::wstring_convert<std::codecvt_utf8<wchar_t>> codec;
    if (source && !std::getenv("WIPFC_LEGACY")) {
        if (bytes.compare(0, 3, "\xef\xbb\xbf") == 0) bytes.erase(0, 3);
        try {
            auto result = codec.from_bytes(bytes);
            if (codec.converted() == bytes.size()) return result;
        } catch (const std::range_error &) {
            // Legacy IPF files often contain OEM line drawing characters.
        }
    }
    return codec.from_bytes(convert(bytes, encoding.c_str(), "UTF-8"));
}

std::string utf8(const std::wstring &text)
{
    return std::wstring_convert<std::codecvt_utf8<wchar_t>>().to_bytes(text);
}

std::string encoded(const std::wstring &text)
{
    return convert(utf8(text), "UTF-8", encoding.c_str());
}

size_t encodeField(char *dest, const wchar_t *text, size_t capacity)
{
    auto bytes = encoded(text);
    if (bytes.size() > capacity) throw FatalError(ERR_T_CONV);
    std::memcpy(dest, bytes.c_str(), bytes.size());
    if (bytes.size() < capacity) dest[bytes.size()] = 0;
    return bytes.size();
}
