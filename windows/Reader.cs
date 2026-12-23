using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace CrxView;

internal record Part(string Text, int Target, bool Fixed);
internal record Topic(int Index, string Title, int Level, bool Hidden, List<Part> Parts)
{
    internal bool HasImage { get; init; }
    internal bool Partial { get; init; }
    public override string ToString() => Title;
    public string Body => string.Concat(Parts.Select(p => p.Text));
}

internal record Book(string Title, List<Topic> Topics) : IDisposable
{
    internal List<Topic> Bookmarks { get; } = new();
    internal BookHandle? Scan { get; init; }
    public void Dispose() => Scan?.Dispose();

    public IEnumerable<Topic> Find(string query) => Topics.Where(t =>
        query.Length == 0 ? !t.Hidden :
        t.Title.Contains(query, StringComparison.OrdinalIgnoreCase) ||
        t.Body.Contains(query, StringComparison.OrdinalIgnoreCase));
}

internal sealed class BookHandle : SafeHandleZeroOrMinusOneIsInvalid
{
    public BookHandle() : base(true) { }
    protected override bool ReleaseHandle()
    {
        Native.inf_close(handle);
        return true;
    }
}

// Blittable views of crexx/inf.h. Page, block and span pointers are borrowed.
internal static class Native
{
    private const string Library = "crxview_engine.dll";

    [StructLayout(LayoutKind.Sequential)]
    internal struct Page
    {
        public nint Title, Text;
        public int Level, Hidden;
        public nuint BlockCount, AutoCount;
        public nint Blocks, Automatic, Drawing;
        public int Partial;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Block
    {
        public nint Text;
        public int Fixed, Reflow;
        public long Image;
        public nuint SpanCount;
        public nint Spans;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Span
    {
        public nuint Start, Length;
        public int Target, Code, Traits;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Bookmark
    {
        public nint Title;
        public int Level;
        public nuint Index;
    }

    [DllImport(Library)] internal static extern nint inf_bookmarks(BookHandle book, out nuint count);
    [DllImport(Library, ExactSpelling = true)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.AssemblyDirectory)]
    internal static extern BookHandle inf_open([MarshalAs(UnmanagedType.LPUTF8Str)] string path, out int status);
    [DllImport(Library)] internal static extern void inf_close(nint book);
    [DllImport(Library)] internal static extern nuint inf_topic_count(BookHandle book);
    [DllImport(Library)] internal static extern nint inf_title(BookHandle book);
    [DllImport(Library)] internal static extern nint inf_get_page(BookHandle book, nuint index);
    [DllImport(Library)] internal static extern int inf_is_djvu(BookHandle book);
    [DllImport(Library)] internal static extern nint inf_djvu_image(BookHandle book, nuint index,
        out nuint width, out nuint height);
    [DllImport(Library)] internal static extern void inf_free(nint pixels);
}

internal static class Reader
{
    // Serialize VM entry and let canceled page requests leave the queue before decoding.
    private static readonly SemaphoreSlim Engine = new(1, 1);

    internal static Task<Book> OpenAsync(string path, CancellationToken token) =>
        Task.Run(() => Open(path, token), token);

    private static Book Open(string path, CancellationToken token)
    {
        string ext = Path.GetExtension(path).ToLowerInvariant();
        bool other = ext is ".boo" or ".pdf" or ".djv" or ".djvu";
        using var source = File.OpenRead(path);
        int limitMiB = ext == ".pdf" ? 1024 : other ? 256 : 64;
        if (source.Length < (other ? 16 : 155) || source.Length > limitMiB * 1024 * 1024)
            throw new InvalidDataException("Invalid or oversized document.");
        if (!other)
        {
            Span<byte> header = stackalloc byte[3];
            source.ReadExactly(header);
            if (!header.SequenceEqual("HSP"u8)) throw new InvalidDataException("Invalid INF or HLP signature.");
        }

        Engine.Wait(token);
        BookHandle? handle = null;
        try
        {
            handle = Native.inf_open(source.Name, out int status);
            token.ThrowIfCancellationRequested();
            if (handle.IsInvalid)
                throw new InvalidDataException(status switch
                {
                    2 => "Document exceeds the native reader limits.",
                    3 => "The native cREXX engine could not read this document.",
                    4 => "Cannot read the document file.",
                    _ => "Invalid or unsupported document."
                });

            bool scan = Native.inf_is_djvu(handle) != 0;
            int count = checked((int)Native.inf_topic_count(handle));
            var topics = new List<Topic>(count);
            for (int i = 0; i < count; i++)
            {
                token.ThrowIfCancellationRequested();
                var page = Marshal.PtrToStructure<Native.Page>(Native.inf_get_page(handle, (nuint)i));
                var parts = new List<Part>();
                for (nuint j = 0; j < page.BlockCount; j++)
                {
                    var block = Element<Native.Block>(page.Blocks, j);
                    if (parts.Count != 0) parts.Add(new("\n\n", -1, false));
                    if (block.Image >= 0) parts.Add(new("[Image]", -1, false));
                    else AppendText(parts, block);
                }
                topics.Add(new(i, Text(page.Title), page.Level, page.Hidden != 0, parts)
                {
                    HasImage = scan && page.Drawing != 0,
                    Partial = page.Partial != 0
                });
            }
            var book = new Book(Text(Native.inf_title(handle)), topics) { Scan = scan ? handle : null };
            var marks = Native.inf_bookmarks(handle, out nuint length);
            for (nuint i = 0; marks != 0 && i < length; i++)
            {
                var mark = Element<Native.Bookmark>(marks, i);
                if (mark.Index < (nuint)count)
                    book.Bookmarks.Add(new((int)mark.Index, Text(mark.Title), mark.Level, false, new()));
            }
            // Only DjVu needs the native book for later, on-demand rasterization.
            if (scan) handle = null;
            return book;
        }
        finally
        {
            handle?.Dispose();
            Engine.Release();
        }
    }

    private static T Element<T>(nint address, nuint index) where T : unmanaged =>
        Marshal.PtrToStructure<T>(address + checked((int)index * Marshal.SizeOf<T>()));

    private static string Text(nint address) => Marshal.PtrToStringUTF8(address) ?? "";

    private static void AppendText(List<Part> parts, Native.Block block)
    {
        // Native offsets count UTF-8 bytes. Slice before converting to UTF-16.
        int position = 0;
        bool mono = block.Fixed != 0;
        for (nuint i = 0; i < block.SpanCount; i++)
        {
            var span = Element<Native.Span>(block.Spans, i);
            if (span.Code != 0 || span.Length == 0) continue;
            int start = checked((int)span.Start);
            int length = checked((int)span.Length);
            if (start < position) continue;
            if (start > position)
                parts.Add(new(Marshal.PtrToStringUTF8(block.Text + position, start - position)!, -1, mono));
            parts.Add(new(Marshal.PtrToStringUTF8(block.Text + start, length)!, span.Target, mono));
            position = checked(start + length);
        }
        string tail = Text(block.Text + position);
        if (tail.Length > 0) parts.Add(new(tail, -1, mono));
    }

    internal static Raster RenderScan(Book book, int index, CancellationToken token)
    {
        var handle = book.Scan ?? throw new InvalidOperationException("Not a DjVu book.");
        Engine.Wait(token);
        nint pixels = 0;
        try
        {
            pixels = Native.inf_djvu_image(handle, checked((nuint)index), out nuint width, out nuint height);
            token.ThrowIfCancellationRequested();
            if (pixels == 0) throw new InvalidDataException("Unable to decode DjVu page.");
            int w = checked((int)width), h = checked((int)height);
            var row = new byte[checked(w * 3)];
            var bgra = new byte[checked(w * h * 4)];
            int dst = 0;
            for (int y = 0; y < h; y++)
            {
                token.ThrowIfCancellationRequested();
                Marshal.Copy(pixels + y * row.Length, row, 0, row.Length);
                for (int x = 0; x < row.Length; x += 3)
                {
                    bgra[dst++] = row[x + 2];
                    bgra[dst++] = row[x + 1];
                    bgra[dst++] = row[x];
                    bgra[dst++] = 255;
                }
            }
            return new(w, h, bgra);
        }
        finally
        {
            if (pixels != 0) Native.inf_free(pixels);
            Engine.Release();
        }
    }
}
