using CrxView;
var cover = new PageLayout(5, true, true);
var pairs = new PageLayout(5, true, false);
if (cover.HasSecond(0) || cover.Start(0, 1) != 1 || cover.Start(2) != 1 ||
    cover.Start(1, -1) != 0 || cover.Start(4, 1) != -1 || !cover.HasSecond(3) ||
    pairs.Start(1, -1) != -1 || pairs.Start(1, 1) != 2 || pairs.HasSecond(4) ||
    new PageLayout(2, false, true).Start(0, 1) != 1)
    throw new Exception("Incorrect spread navigation");
var swipe = new PageSwipe();
int Pan(double distance, long time, bool canTurn = true) => swipe.Scroll(distance, false, canTurn, time);
if (Pan(-96, 0) != 0 || Pan(0, 5) != 0 || Pan(30, 10) != 0 || Pan(0, 15) != 0 ||
    Pan(72, 20) != 1 || Pan(96, 30) != 0 || Pan(0, 35) != 0 || Pan(-80, 500) != -1 ||
    Pan(0, 510) != 0 || Pan(90, 950, false) != 0)
    throw new Exception("Unexpected page swipe direction or repeated turn");
Pan(0, 960);
if (swipe.Wheel(60, 1000) != 0 || swipe.Wheel(60, 1040) != 1 ||
    swipe.Wheel(120, 1100) != 0 || swipe.Wheel(-120, 1500) != -1)
    throw new Exception("Horizontal mouse wheel should turn once per gesture");
// A remote swipe can continue via both paths across multiple recenters.
for (int time = 1550; time <= 2150; time += 50)
{
    if (Pan(96, time) != 0 || Pan(0, time + 1) != 0 || swipe.Wheel(120, time + 2) != 0)
        throw new Exception("Momentum must not turn a second page after recentering");
}
if (Pan(96, 2280) != 1 || Pan(0, 2290) != 0 || swipe.Wheel(120, 2410) != 0 ||
    swipe.Wheel(120, 2590) != 1 || swipe.Wheel(120, 2650) != 0)
    throw new Exception("Quick separate swipes should turn once each");
for (int time = 2700; time <= 2900; time += 40)
    if (Pan(6, time) != 0 || Pan(0, time + 1) != 0)
        throw new Exception("Small residual scroll turned the page");
if (Pan(-90, 2910) != -1) throw new Exception("Residual scroll delayed the next swipe");
// The packaged viewer must be able to open documents without a cREXX installation.
Environment.SetEnvironmentVariable("CREXX_BIN", Path.Combine(AppContext.BaseDirectory, "missing"));
Environment.SetEnvironmentVariable("CREXX_HOME", Path.Combine(AppContext.BaseDirectory, "missing"));
var paper = new Raster(4, 1, [255,255,255,255, 0,0,0,255, 128,128,128,255, 0,0,255,255]);
var small = paper.Thumbnail(2);
if (small.Width != 2 || small.Height != 1 || small.Pixels[4] != 128)
    throw new Exception("Incorrect scan thumbnail");
paper.ApplyNightMode(default);
if (!paper.Pixels.SequenceEqual(new byte[] {30,30,30,255, 226,226,226,255, 128,128,128,255, 0,0,255,255}))
    throw new Exception("Night mode paper, ink, gray or color mismatch");
var folder = "../crexx/compiler/test/reference";
var books = new Dictionary<string,Book>();
foreach (var path in Directory.GetFiles(folder, "*.inf"))
{
    var book = await Reader.OpenAsync(path, default);
    books.Add(Path.GetFileNameWithoutExtension(path), book);
    if (book.Topics.Count == 0) throw new Exception(path);
}
var hello = books["hello"];
if (hello.Title != "Hello from crexx" || hello.Topics[0].Title != "Introduction" ||
    hello.Topics[0].Body != "This book was compiled entirely by crexx.")
    throw new Exception(hello.Title + " / " + hello.Topics[0].Title + " / " + hello.Topics[0].Body);
if (!books["two"].Topics[1].Body.Contains("Hello world!")) throw new Exception("Second topic");
if (books["levels"].Find("FOUR FIVE").Single().Title != "Second" ||
    books["levels"].Find("third").Single().Level != 2 ||
    books["levels"].Find("missing topic").Any()) throw new Exception("Search and levels");
if (!books["links"].Topics[0].Parts.Any(p => p.Text == "hello" && p.Target == 1))
    throw new Exception("Link target");
using (var help = await Reader.OpenAsync(Path.Combine(folder, "links.hlp"), default))
    if (!help.Topics[0].Parts.Any(p => p.Target == 1)) throw new Exception("HLP link");
var unicode = Path.Combine(Path.GetTempPath(), $"crxview 東京 café {Guid.NewGuid():N}.inf");
File.Copy(Path.Combine(folder, "hello.inf"), unicode);
try
{
    using var copy = await Reader.OpenAsync(unicode, default);
    if (copy.Title != hello.Title) throw new Exception("Unicode path");
}
finally { File.Delete(unicode); }
try {
    await Reader.OpenAsync("../crexx/inf_reader.crexx", default);
    throw new Exception("Accepted a source file");
} catch (InvalidDataException) { }
Console.WriteLine($"Read {books.Count} books. Text, navigation, links and invalid input checks passed.");

if (args.Contains("--documents"))
{
    async Task<Book> Open(string name) => await Reader.OpenAsync("obj/" + name, default);
    var boo = await Open("sample.boo");
    if (boo.Title != "Sample" || boo.Topics.Single().Title != "Introduction" ||
        !boo.Find("Hello reader").Any()) throw new Exception("BookManager: " + boo.Title + boo.Topics[0]);
    var pdf = await Open("pages.pdf");
    if (pdf.Bookmarks.Single() is not { Title: "Next chapter", Index: 1 })
        throw new Exception("PDF outline");
    if (pdf.Topics.Count != 2 || !pdf.Topics[0].Body.Contains("First (page) café") ||
        !pdf.Topics[1].Body.Contains("Second page")) throw new Exception(string.Join("/", pdf.Topics.Select(t => t.Body)));
    if ((await Open("no-text.pdf")).Topics.Count != 2) throw new Exception("PDF without text");
    using var single = await Open("single.djv");
    var mono = Reader.RenderScan(single, 0, default);
    if (mono.Pixels[^4] != 0 || mono.Pixels[0] != 255) throw new Exception("Monochrome DjVu");
    using var scan = await Open("bundle.djvu");
    if (single.Bookmarks.Count != 0 || scan.Bookmarks.Count != 2 ||
        scan.Bookmarks[1].Index != 1 || scan.Bookmarks[1].Level <= scan.Bookmarks[0].Level)
        throw new Exception("DjVu outline");
    if (scan.Topics.Count != 2 || scan.Find("Café").Single().Index != 1 || scan.Topics[0].Body != "Hello")
        throw new Exception("DjVu OCR");
    foreach (var topic in scan.Topics)
    {
        var image = Reader.RenderScan(scan, topic.Index, default);
        int pixel = 4 * (topic.Index == 0 ? 9 : 14);
        if (image.Width != 8 || image.Height != 8 || !image.Pixels.AsSpan(pixel, 4).SequenceEqual(new byte[] {0,0,255,255}))
            throw new Exception("DjVu palette or rotation");
        image.ApplyNightMode(default);
        if (image.Pixels[0] != 30 || image.Pixels[pixel + 2] != 255 || image.Pixels[pixel] != 0)
            throw new Exception("DjVu night mode palette");
    }
    try { await Open("truncated.djvu"); throw new Exception("Accepted truncated DjVu"); }
    catch (InvalidDataException) { }
    foreach (var (name, count) in new Dictionary<string, int>
    {
        ["ELBDGX00"] = 56, ["ELBECX01"] = 45, ["ELBEGX00"] = 166, ["ELBGIM02"] = 72,
        ["ELBIPX04"] = 40, ["ELBPGX04"] = 329, ["ELBPRX04"] = 1102
    })
    {
        using var sample = await Reader.OpenAsync($"../boo/{name}.BOO", default);
        if (sample.Topics.Count != count || !sample.Find("Prolog").Any() ||
            !sample.Topics.SelectMany(t => t.Parts).Any(p => p.Target >= 0))
            throw new Exception($"BookManager sample {name}");
    }
    Console.WriteLine("BookManager, PDF and DjVu checks passed.");
}
