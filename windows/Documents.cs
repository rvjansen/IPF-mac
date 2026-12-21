using System.IO.Compression;
using System.Text;

namespace CrxView;

internal record Raster(int Width, int Height, byte[] Pixels)
{
    // PDFNightMode in macos/viewer/PDFPageView.swift, applied to sRGB BGRA pixels.
    // Map neutral paper to charcoal and ink to light gray, retaining saturated colors.
    internal void ApplyNightMode(CancellationToken token)
    {
        for (int i = 0; i < Pixels.Length; i += 4)
        {
            if ((i & 65535) == 0) token.ThrowIfCancellationRequested();
            int b = Pixels[i], g = Pixels[i + 1], r = Pixels[i + 2];
            int spread = Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));
            if (spread >= 76) continue;
            int color = Math.Max(0, spread - 36);
            int gray = 226 - ((r + 2 * g + b) * 49 + 127) / 255;
            for (int j = i; j < i + 3; j++)
                Pixels[j] = (byte)((gray * (40 - color) + Pixels[j] * color + 20) / 40);
        }
    }
}

internal static partial class Reader
{
    private static async Task<Book> OpenDocument(byte[] data, string title, string ext, string module, CancellationToken token)
    {
        using var work = new Workspace(module);
        await File.WriteAllBytesAsync(work.FileName, data, token);
        var lines = new List<string>();
        bool scan = ext is ".djvu" or ".djv";
        if (scan)
            await work.Run("djvu_reader", token, lines.Add, "book");
        else
        {
            bool pdf = ext == ".pdf";
            using (var fields = new StreamWriter(work.Fields, false, new UTF8Encoding(false)) { NewLine = "\n" })
            {
                if (pdf)
                {
                    fields.WriteLine("text");
                    long bytes = 0;
                    await work.Run("pdf_reader", token, line =>
                    {
                        if (line.StartsWith('P')) fields.WriteLine(line);
                        else
                        {
                            var stream = PdfStream(data, line);
                            if ((bytes += stream.Length) > 64 * 1024 * 1024)
                                throw new InvalidDataException("PDF text stream limit exceeded.");
                            fields.WriteLine(Convert.ToHexString(stream));
                        }
                    }, "book");
                }
                else await work.Run("boo_reader", token, fields.WriteLine, "book");
            }
            await work.Run(pdf ? "pdf_reader" : "boo_layout", token, lines.Add, "--fields", "fields");
        }

        var topics = new List<Topic>();
        for (int i = 0; i < lines.Count; i++)
        {
            token.ThrowIfCancellationRequested();
            string line = lines[i];
            if (line.Length == 0) continue;
            switch (line[0])
            {
                case 'D' when line.Length > 1:
                    title = line[1..];
                    break;
                case 'T':
                    var t = line[1..].Split(' ', 3);
                    topics.Add(new(topics.Count, t[2], int.Parse(t[0]), t[1] == "1", new()));
                    break;
                case 'J':
                    topics[^1].Partial = line[1] == '1';
                    topics[^1].Drawing = line[3..];
                    break;
                case 'B':
                    var body = new StringBuilder(line[5..]);
                    while (i + 1 < lines.Count && lines[i + 1].StartsWith('>'))
                        body.Append('\n').Append(lines[++i].AsSpan(1));
                    var parts = topics[^1].Parts;
                    if (parts.Count > 0) parts.Add(new("\n\n", -1, false));
                    string text = body.ToString();
                    if (scan) text = Encoding.UTF8.GetString(Convert.FromHexString(text));
                    bool fixedWidth = line[1] == '1';
                    int start = 0;
                    while (i + 1 < lines.Count && lines[i + 1] is ['L' or 'F', ..])
                    {
                        string span = lines[++i];
                        if (span[0] != 'L') continue;
                        var link = span[1..].Split(' ');
                        int offset = int.Parse(link[1]), end = checked(offset + int.Parse(link[2]));
                        if (offset < start || end > text.Length || end <= offset) continue;
                        if (start < offset) parts.Add(new(text[start..offset], -1, fixedWidth));
                        parts.Add(new(text[offset..end], int.Parse(link[0]), fixedWidth));
                        start = end;
                    }
                    if (start < text.Length) parts.Add(new(text[start..], -1, fixedWidth));
                    break;
            }
        }
        if (topics.Count == 0) throw new InvalidDataException("Document contains no readable pages.");
        return new(title, topics) { Scan = scan ? data : null };
    }

    private static byte[] PdfStream(byte[] data, string line)
    {
        var fields = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        int start = int.Parse(fields[1]), length = int.Parse(fields[2]);
        const int limit = 8 * 1024 * 1024;
        if (start < 0 || length < 1 || length > limit || start > data.Length - length)
            throw new InvalidDataException("Invalid PDF stream.");
        if (fields[3] == "0") return data.AsSpan(start, length).ToArray();
        using var input = new MemoryStream(data, start, length);
        using var z = new ZLibStream(input, CompressionMode.Decompress);
        using var output = new MemoryStream();
        var buffer = new byte[32768];
        int n;
        while ((n = z.Read(buffer)) > 0)
        {
            if (output.Length + n > limit) throw new InvalidDataException("PDF stream too large.");
            output.Write(buffer, 0, n);
        }
        return output.ToArray();
    }

    // Match the portable bridge's JB2 symbol coordinates and palette ordering.
    internal static async Task<Raster> RenderScan(byte[] data, string spec, string module, CancellationToken token)
    {
        var fields = spec.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        int w = int.Parse(fields[4]), h = int.Parse(fields[5]), rotation = int.Parse(fields[8]);
        if (w < 1 || h < 1 || (long)w * h > 64_000_000) throw new InvalidDataException("Invalid scan dimensions.");
        var pixels = new byte[w * h * 4];
        Array.Fill(pixels, (byte)255);
        var symbols = new List<(int Width, int Height, string Bits)>();
        byte[] colors = [];
        int color = 0;
        long workPixels = 0;
        using var work = new Workspace(module);
        await File.WriteAllBytesAsync(work.FileName, data, token);
        await work.Run("djvu_reader", token, line =>
        {
            if (line == "D") return;
            if (line.StartsWith("C ")) { colors = Convert.FromHexString(line[2..]); return; }
            var f = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            if (f[0] == "S")
            {
                int width = int.Parse(f[1]), height = int.Parse(f[2]);
                if (width < 0 || height < 0 || ((long)width * height + 5) / 6 != f[7].Length)
                    throw new InvalidDataException("Invalid DjVu symbol.");
                symbols.Add((width, height, f[7]));
                return;
            }
            if (f[0] != "P") throw new InvalidDataException("Invalid DjVu placement.");
            var mark = symbols[int.Parse(f[1]) - 1];
            int x = int.Parse(f[2]), y = int.Parse(f[3]);
            if ((workPixels += (long)mark.Width * mark.Height) > 128 * 1024 * 1024)
                throw new InvalidDataException("DjVu drawing limit exceeded.");
            for (int j = 0; j < mark.Height; j++)
            {
                token.ThrowIfCancellationRequested();
                int row = y + j;
                if ((uint)row >= h) continue;
                for (int i = 0; i < mark.Width; i++)
                {
                    int col = x + i, bit = j * mark.Width + i;
                    if ((uint)col >= w || ((mark.Bits[bit / 6] - 33) & (32 >> (bit % 6))) == 0) continue;
                    int offset = rotation switch
                    {
                        2 => w * h - 1 - (row * w + col),
                        5 => col * h + h - 1 - row,
                        6 => (w - 1 - col) * h + row,
                        _ => row * w + col
                    };
                    for (int channel = 0; channel < 3; channel++)
                        pixels[4 * offset + channel] = color + 2 < colors.Length ? colors[color + channel] : (byte)0;
                }
            }
            color += 3;
        }, "book", spec);
        return rotation is 5 or 6 ? new(h, w, pixels) : new(w, h, pixels);
    }
}
