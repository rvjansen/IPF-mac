namespace CrxView;

internal record Raster(int Width, int Height, byte[] Pixels)
{
    internal Raster Thumbnail(int limit)
    {
        double scale = (double)limit / Math.Max(Width, Height);
        if (scale >= 1) return this;
        int width = Math.Max(1, (int)(Width * scale));
        int height = Math.Max(1, (int)(Height * scale));
        byte[] result = new byte[width * height * 4];
        for (int y = 0; y < height; y++)
            for (int x = 0; x < width; x++)
                Buffer.BlockCopy(Pixels, ((int)(y / scale) * Width + (int)(x / scale)) * 4,
                    result, (y * width + x) * 4, 4);
        return new(width, height, result);
    }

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

internal readonly record struct PageLayout(int Count, bool Paired, bool SeparateCover)
{
    private int Width => Paired ? 2 : 1;
    private int Offset => Paired && SeparateCover ? 1 : 0;
    internal int Start(int index, int step = 0)
    {
        int spread = (index + Offset) / Width + step;
        int first = Math.Max(0, spread * Width - Offset);
        return spread < 0 || first >= Count ? -1 : first;
    }

    internal bool HasSecond(int first) =>
        first + 1 < Count && Start(first + 1) == first;
}
