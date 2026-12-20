# rxipfc

Compile IPF source into OS/2 HSP 2.2 INF and HLP books. All compiler logic is in [rxipfc.crexx](rxipfc.crexx). The
native executable uses the crexx standard library and runtime. It does
not invoke ipfc or need an existing INF file.

The build expects `rxc`, `rxas` and `rxforge` on PATH, with `library.rxbin`
and `classlib.rxbin` in the same directory as `rxforge` (or set `CREXX_BIN`).
It forges the compiler and both libraries together with `--no-stdlib -s`.
From the repository root, build and run with

```sh
make rxipfc
macos/build/bin/rxipfc crexx/compiler/test/hello.ipf macos/build/hello.inf
```

The two file arguments are the source and destination. Use a separate
destination file. Successful compilation overwrites it. Parsing and layout
checks finish before the compiler opens the destination for writing.

A `.hlp` extension selects help output, including a named panel map. Use
`-i` to force INF. The compiler accepts `-q` for script compatibility.

| Option | Effect |
| --- | --- |
| `--cp850` | Read a legacy CP850 source and includes. The default input is UTF-8. |
| `-l en_US` | Write CP850, the default. |
| `-l en_US437` | Write CP437. |
| `--utf8` or `-l enUSUTF8` | Write UTF-8 with code page field zero. |

For example, build the viewer sample from the macOS project directory.

```sh
cd macos
build/bin/rxipfc viewer/Sample.ipf build/Sample.inf
build/bin/rxipfc --cp850 test/pos/pos5.ipf build/blocks.inf
build/bin/rxipfc -l enUSUTF8 ../crexx/compiler/test/profiles/unicode.ipf build/unicode.inf
```

## Writing a source file

```text
.nameit symbol=language text='crexx'
:userdoc.
:title.Hello from &language.
:docprof.
:h1 res=1.Introduction
:i1 id='intro'.Introduction
:p.This book was compiled entirely by &language.&per.
:h2.More information
:p.Read on for details.
:euserdoc.
```

Start block tags on their own lines. Inline markup can appear within
paragraphs. Blank lines outside literal blocks are ignored. Use `:p.` for a
paragraph, `.br` for a break, and `&colon.` or `&amp.` for literal markup.
The English entity tables come from the original helper data.
`.nameit` supports single-quoted literal values. `.im` includes a file,
with nesting limited to 16. The compiler looks for files in the working
directory, beside the source and in colon-separated `IPFCIMBED` or
`IPFCARTWORK` search paths. Compile trusted sources because directives
can read local files.

## Supported features and limits

- Headings h1–h6, hidden topics, resources, IDs, footnotes, forward links,
  automatic links, heading references, primary and secondary indexes,
  synonyms, command indexes, and basic control groups and buttons.
- Highlighting, colors, fonts, margins, message labels, lists, examples,
  character graphics and figures. Tables support column widths, multiline
  cells, horizontal and vertical rules and three frame styles.
- OS/2 core BMP and uncompressed Windows BITMAPINFOHEADER images at
  1, 4, 8 and 24 bits per pixel. The writer emits MSB-first LZW blocks
  and falls back to raw scan lines when compression would increase size.
- Topics split into cells at 245 distinct local words or 64,000 packed
  bytes. Each topic's 255-byte table-of-contents record must fit its
  heading, optional controls and all two-byte cell IDs. A title has 48
  bytes, and a dictionary word has 254. The global dictionary has at most
  65,535 entries. Short search records support up to 2,024 topics.

This is a subset of the original compiler. English profiles provide the
language-specific defaults. UTF-8 permits other scripts but supplies no
language-specific word breaking. External database links, arbitrary
viewport and hotspot geometry, nested macro expansion, all original
attribute combinations and the full ipfc command line are outside this
version. Some attributes are ignored. The Swift viewer displays a subset
of OS/2 presentation controls. Run-time behavior of application-specific
controls and HLP integration has not been verified on OS/2. Error line
numbers refer to the expanded input after includes and inline tag splitting.

## Dictionary and search index

The parser assigns a stable integer to each spelling with the class library's
AVL-backed `StringTreeMap`. A 512-slot cache checks the spelling before
reusing the ID. The dictionary test includes colliding words `aa` and `qq`,
prefixes and different capitalizations. A single ordered traversal produces
the final word numbers. Only each cell's bounded list of members is sorted
during output.

Search indexing records one page number per distinct word on that page.
The writer chooses the smallest supported record from the occurrence count
and last page. Sparse lists can be written directly. The compiler still
holds the token stream and output in memory. Large vocabularies increase
the cost of the AVL nodes and auxiliary arrays.

## Regression tests

`make rxipfc-check` requires the [viewer build dependencies](../../README.md)
and uses [reference books](test/reference) produced by the original ipfc
at commit `8e2959c`. The [test script](test/check.sh) performs exact
binary comparisons on the small fixtures and two HLP examples. It checks
all ten original positive books and the viewer sample using the cREXX reader. For books with different internal layouts, strict comparisons
check topic metadata, resource maps, text blocks, fixed-width status,
automatic links, link spans and decoded bitmap bytes. Additional tests
cover rebuilding an exported project, multiple cells, three output profiles
and error handling. Generated books are under `macos/build/compiler/test/`.

## Performance

The expanded compiler took 9.76 ms on Hello, 92.21 ms on 50,000 words
sharing a 100-word vocabulary, and 103.95 ms on 10,000 distinct words
in ascending order. The corresponding peak resident sizes were 15.0,
30.1 and 63.5 MiB. The table below preserves measurements from the
earlier plain-text optimization pass.

### Plain-text compiler before and after optimization

Run `make rxipfc-benchmark` from the repository root on macOS with Python 3.
The [benchmark](test/benchmark.py) times a fresh process for each compilation,
including startup, file I/O and exit. It discards one warm-up per input and reports medians of seven runs.
It checks each output against the warm-up outside the timed interval. For a longer
run after building, use `python3 crexx/compiler/test/benchmark.py --runs 15`.

The following measurements are from one arm64 Mac running macOS 27.2.1.
Times are elapsed milliseconds. Memory is median peak resident size per
process in MiB, including runtime and mapped pages.

Both rxipfc builds were measured again on the same machine, each paired
with the reference compiler. The ipfc column is from the optimized run.

| Workload | ipfc ms | Before ms | After ms | Speedup | Before MiB | After MiB |
|:---|---:|---:|---:|---:|---:|---:|
| Hello example | 5.31 | 14.47 | 9.68 | 1.49× | 19.0 | 14.4 |
| 1,000 shared | 5.85 | 20.60 | 11.80 | 1.75× | 19.0 | 14.9 |
| 10,000 shared | 11.40 | 77.68 | 32.53 | 2.39× | 22.7 | 18.4 |
| 50,000 shared | 31.37 | 289.37 | 77.44 | 3.74× | 42.1 | 28.2 |
| 1,000 distinct, ascending | 7.20 | 26.44 | 17.10 | 1.55× | 19.3 | 17.4 |
| 5,000 distinct, ascending | 15.64 | 150.72 | 47.88 | 3.15× | 26.4 | 36.0 |
| 10,000 distinct, ascending | 27.16 | 515.36 | 85.63 | 6.02× | 38.0 | 57.0 |
| 5,000 distinct, descending | 14.39 | 475.17 | 54.69 | 8.69× | 26.2 | 36.1 |

Generated paragraphs use 100 six-character words. Shared inputs reuse
the same paragraph across topics, five times per topic for the 50,000-word
case. The distinct inputs change the dictionary size and search index.
Reversing the same vocabulary isolates sensitivity to insertion order.
The old compiler shifted global dictionary entries on insertion and scanned
the whole dictionary per topic. The new build also uses crexx STRCHAR and
APPEND instructions to avoid short-lived strings and repeated buffer copies.
The speedups include the change in native packaging. The tiny example
includes compilation work and only approximates startup overhead. These
synthetic tests cover plain text and cannot predict every book's performance.
