# IBM OS/2 manuals

Start with [IPF Programming Guide and Reference](ipfref.inf). In infviewer
press Command-F and search for **IPF Tag Reference** to look up markup.

| IBM Toolkit book | Useful topics in this edition |
| --- | --- |
| [IPF Programming Guide and Reference](ipfref.inf) | 155 Starting the IPF Compiler, 161 Interpreting IPFC Error Messages, 171 IPF Tag Reference |
| [Using Your Toolkit](usetlkt.inf) | 121 IPF Sample Program, 235 IPFC, 240 IPFC Environment Variables |
| [Presentation Manager Programming Guide and Reference, part 3](pm3.inf) | 1791 Help Manager Message Processing, 1792 Help Manager messages |

Open a book from the repository root with the following command.

```sh
open -a "$PWD/build/infviewer.app" "$PWD/doc/ipfref.inf"
```

These files are unmodified IBM books from the OS/2 Toolkit on the VisualAge
C++ 4.0 CD. They stay local and are excluded from Git and release packages.
To populate a fresh checkout from the same disc image, run this from the
repository root, substituting the path to your ISO.

```sh
bsdtar -xkf /path/to/990127_1101.iso -C doc --strip-components 3 \
    vacpp/toolkit/book/ipfref.inf vacpp/toolkit/book/usetlkt.inf vacpp/toolkit/book/pm3.inf
(cd doc && shasum -a 256 -c SHA256SUMS)
```

## Earlier printed edition

IBM's [OS/2 2.0 Information Presentation Facility Guide and Reference][guide]
(March 1992, S10G-6262-00) is available as a scanned PDF. Run
`make doc-pdf` from the repository root to download it to this directory.

[guide]: https://www.bitsavers.org/pdf/ibm/pc/os2/OS2_2.x/IBM_OS2_2.0_Technical_Library_1992/S10G-6262-00_OS2_2.0_Information_Presentation_Facility_Guide_and_Reference_199203.pdf
