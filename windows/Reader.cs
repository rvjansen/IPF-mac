using System.Diagnostics;
using System.Text;
using System.Buffers.Binary;

namespace CrxView;

internal record Part(string Text, int Target, bool Fixed);
internal record Topic(int Index, string Title, int Level, bool Hidden, List<Part> Parts)
{
    internal string? Drawing { get; set; }
    internal bool Partial { get; set; }
    public string Body => string.Concat(Parts.Select(p => p.Text));
}
internal record Book(string Title, List<Topic> Topics)
{
    internal byte[]? Scan { get; init; }
    public IEnumerable<Topic> Find(string query) => Topics.Where(t =>
        query.Length == 0 ? !t.Hidden :
        t.Title.Contains(query, StringComparison.OrdinalIgnoreCase) ||
        t.Body.Contains(query, StringComparison.OrdinalIgnoreCase));
}

internal static partial class Reader
{
    // Keep book paths out of the VM's module search path and read a stable snapshot.
    internal static async Task<Book> OpenAsync(string path, string module, CancellationToken token)
    {
        string ext = Path.GetExtension(path).ToLowerInvariant();
        bool other = ext is ".boo" or ".pdf" or ".djv" or ".djvu";
        using var source = File.OpenRead(path);
        if (source.Length < (other ? 16 : 155) || source.Length > (other ? 256 : 64) * 1024 * 1024)
            throw new InvalidDataException("Invalid or oversized document.");
        var data = new byte[(int)source.Length];
        await source.ReadExactlyAsync(data, token);
        if (other)
            return await OpenDocument(data, Path.GetFileName(path), ext, module, token);
        if (!data.AsSpan(0, 3).SequenceEqual("HSP"u8))
            throw new InvalidDataException("This file is not an OS/2 INF or HLP book.");

        using var work = new Workspace(module);
        await File.WriteAllBytesAsync(work.FileName, data, token);
        var records = new List<long>();
        await work.Run("inf_reader", token, line =>
        {
            if (records.Count > 8_000_000 || line.Length > 256)
                throw new InvalidDataException("Book exceeds the record limit.");
            foreach (var field in line.Split(' ', StringSplitOptions.RemoveEmptyEntries))
                records.Add(long.Parse(field, System.Globalization.CultureInfo.InvariantCulture));
        }, "book");
        return Decode(data, records, token);
    }

    private sealed class Workspace(string module) : IDisposable
    {
        private readonly DirectoryInfo work = Directory.CreateTempSubdirectory("crxview-");
        public string FileName => Path.Combine(work.FullName, "book");
        public string Fields => Path.Combine(work.FullName, "fields");
        public void Dispose()
        {
            File.Delete(FileName);
            File.Delete(Fields);
            work.Delete();
        }

        public async Task Run(string name, CancellationToken token, Action<string> accept, params string[] args)
        {
            string bin = Environment.GetEnvironmentVariable("CREXX_BIN") ??
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "crexx_release", "bin");
            string vm = Path.Combine(bin, "rxvm.exe");
            string reader = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(module))!, name + ".rxbin");
            if (!File.Exists(vm) || !File.Exists(reader))
                throw new FileNotFoundException($"Missing rxvm.exe or {name}.rxbin. Check CREXX_BIN and rebuild the viewer.");
            var start = new ProcessStartInfo(vm)
            {
                WorkingDirectory = work.FullName, UseShellExecute = false,
                RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8, ArgumentList = { reader, "-a" }
            };
            foreach (var arg in args) start.ArgumentList.Add(arg);
            using var process = Process.Start(start) ?? throw new IOException("Cannot start cREXX.");
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromMinutes(2));
            var error = process.StandardError.ReadToEndAsync();
            try
            {
                long total = 0;
                while (await process.StandardOutput.ReadLineAsync(timeout.Token) is string line)
                {
                    if ((total += line.Length + 1) > 128 * 1024 * 1024)
                        throw new InvalidDataException("Reader output limit exceeded.");
                    accept(line);
                }
                await process.WaitForExitAsync(timeout.Token);
                var message = await error;
                if (process.ExitCode != 0)
                    throw new InvalidDataException("cREXX could not decode this document. " + message.Trim());
            }
            finally
            {
                if (!process.HasExited) { process.Kill(true); await process.WaitForExitAsync(); }
            }
        }
    }
    // Consume the numeric stream from inf_reader.crexx. Offsets are bytes, topic IDs are zero-based.
    private static Book Decode(byte[] data, List<long> r, CancellationToken token)
    {
        int cursor = 0;
        int Next() => checked((int)r[cursor++]);
        int count = Next(); cursor++;
        int cells = Next(); cursor++;
        int words = Next(); cursor++;
        int locale = Next();
        if (count is < 1 or > 65535 || cells is < 0 or > 65535 || words is < 0 or > 65535)
            throw new InvalidDataException("Invalid book header.");
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        int cp = locale == 0 ? 850 : BinaryPrimitives.ReadUInt16LittleEndian(data.AsSpan(checked(locale + 8)));
        var encoding = Encoding.GetEncoding(cp == 0 ? 850 : cp);
        string SpanText(int lo, int hi) => encoding.GetString(data, lo, hi - lo).Split('\0')[0];
        var dict = new string[words + 1];
        for (int i = 1; i <= words; i++) dict[i] = SpanText(Next(), Next());
        var topics = new List<Topic>();
        var ids = new int[count][];
        for (int i = 0; i < count; i++)
        {
            string title = SpanText(Next(), Next());
            bool hidden = Next() != 0;
            topics.Add(new(i, title.Length == 0 ? $"Topic {i+1}" : title, Next(), hidden, new()));
            ids[i] = new int[Next()];
            for (int j = 0; j < ids[i].Length; j++) ids[i][j] = Next();
        }
        var offsets = new int[cells];
        for (int i = 0; i < cells; i++)
        {
            offsets[i] = cursor;
            int op;
            while ((op = Next()) != 0)
            {
                if (op < -11 || op > words) throw new InvalidDataException("Invalid cell.");
                if (op is -7 or -8 or -11) cursor++;
            }
        }
        if (cursor != r.Count) throw new InvalidDataException("Unexpected trailing records.");
        int budget = 32_000_000;
        foreach (var topic in topics)
        {
            token.ThrowIfCancellationRequested();
            var text = new StringBuilder();
            bool mono = false, pending = false;
            int target = -1;
            void Flush()
            {
                if (text.Length != 0) topic.Parts.Add(new(text.ToString(), target, mono));
                text.Clear();
            }
            foreach (int id in ids[topic.Index])
            {
                cursor = offsets[id];
                bool spacing = true;
                int op;
                while ((op = Next()) != 0)
                {
                    if (--budget < 0) throw new InvalidDataException("Book exceeds the text limit.");
                    switch (op)
                    {
                        case > 0:
                            budget -= dict[op].Length;
                            if (pending) text.Append(' ');
                            text.Append(dict[op]);
                            pending = spacing && !mono;
                            break;
                        case -1: case -4:
                            if (text.Length > 0 || topic.Parts.Count > 0) text.Append(op == -1 ? "\n\n" : "\n");
                            pending = false; spacing = true; break;
                        case -3: if (!mono) spacing = !spacing; break;
                        case -5: text.Append(pending ? "  " : " "); pending = false; break;
                        case -6: Flush(); target = -1; break;
                        case -7:
                            if (pending) text.Append(' ');
                            pending = false; Flush(); target = Next(); break;
                        case -8: cursor++; break;
                        case -9: case -10: case -11:
                            Flush(); pending = false;
                            if (op == -11) { cursor++; text.Append("\n[Image]\n"); }
                            else { mono = op == -9; text.Append('\n'); }
                            break;
                    }
                }
            }
            Flush();
        }
        return new(SpanText(107, 155).Trim(), topics);
    }
}
