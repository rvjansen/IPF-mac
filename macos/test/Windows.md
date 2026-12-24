# macOS publication window checks

Run `make viewer` and launch `macos/build/crxview.app` with no other
crxview instances running. Use Activity Monitor to check process counts.

1. Press Command-O and open `macos/test/Markdown.md`. The first file
   replaces the welcome guide. Search for `Café`.
2. From the repository root, run `open -a "$PWD/macos/build/crxview.app" "$PWD/boo/ELBDGX00.BOO"`.
   The book appears in a selected second tab in the same process.
3. Switch back to **A reader’s notebook** in the Window menu. Its search
   is intact. Switch to the BookManager title again.
4. Choose **Window → Detach Tab**. Both documents have separate windows
   in one process. Detach Tab is disabled in each single-document window.
5. Choose **Window → Open Copy in Separate Instance**. A second process
   opens the selected book. Change pages and verify the original stays put.
   Close the copy and confirm that only the second process exits.
6. Close one of the original windows. The other remains usable. Select
   two more files together in the folder picker and check that both open
   as tabs. Close tabs with Command-W. The last close quits crxview.
