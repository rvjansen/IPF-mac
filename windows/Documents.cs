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
