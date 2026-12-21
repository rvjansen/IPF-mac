using CrxView;
var paper = new Raster(4, 1, [255,255,255,255, 0,0,0,255, 128,128,128,255, 0,0,255,255]);
paper.ApplyNightMode(default);
if (!paper.Pixels.SequenceEqual(new byte[] {30,30,30,255, 226,226,226,255, 128,128,128,255, 0,0,255,255}))
    throw new Exception("Night mode paper, ink, gray or color mismatch");
var folder = "../crexx/compiler/test/reference";
var books = new Dictionary<string,Book>();
foreach (var path in Directory.GetFiles(folder, "*.inf"))
{
    var book = await Reader.OpenAsync(path, "obj/inf_reader.rxbin", default);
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
try {
    await Reader.OpenAsync("../crexx/inf_reader.crexx", "obj/inf_reader.rxbin", default);
    throw new Exception("Accepted a source file");
} catch (InvalidDataException) { }
Console.WriteLine($"Read {books.Count} books. Text, navigation, links and invalid input checks passed.");

if (args.Contains("--documents"))
{
    async Task<Book> Open(string name) => await Reader.OpenAsync("obj/" + name, "obj/inf_reader.rxbin", default);
    var boo = await Open("sample.boo");
    if (boo.Title != "Sample" || boo.Topics.Single().Title != "Introduction" ||
        !boo.Find("Hello reader").Any()) throw new Exception("BookManager: " + boo.Title + boo.Topics[0]);
    var pdf = await Open("pages.pdf");
    if (pdf.Topics.Count != 2 || !pdf.Topics[0].Body.Contains("First (page) café") ||
        !pdf.Topics[1].Body.Contains("Second page")) throw new Exception(string.Join("/", pdf.Topics.Select(t => t.Body)));
    if ((await Open("no-text.pdf")).Topics.Count != 2) throw new Exception("PDF without text");
    var single = await Open("single.djv");
    var mono = await Reader.RenderScan(single.Scan!, single.Topics.Single().Drawing!, "obj/djvu_reader.rxbin", default);
    if (mono.Pixels[^4] != 0 || mono.Pixels[0] != 255) throw new Exception("Monochrome DjVu");
    var scan = await Open("bundle.djvu");
    if (scan.Topics.Count != 2 || scan.Find("Café").Single().Index != 1 || scan.Topics[0].Body != "Hello")
        throw new Exception("DjVu OCR");
    foreach (var topic in scan.Topics)
    {
        var image = await Reader.RenderScan(scan.Scan!, topic.Drawing!, "obj/djvu_reader.rxbin", default);
        int pixel = 4 * (topic.Index == 0 ? 9 : 14);
        if (image.Width != 8 || image.Height != 8 || !image.Pixels.AsSpan(pixel, 4).SequenceEqual(new byte[] {0,0,255,255}))
            throw new Exception("DjVu palette or rotation");
        image.ApplyNightMode(default);
        if (image.Pixels[0] != 30 || image.Pixels[pixel + 2] != 255 || image.Pixels[pixel] != 0)
            throw new Exception("DjVu night mode palette");
    }
    try { await Open("truncated.djvu"); throw new Exception("Accepted truncated DjVu"); }
    catch (InvalidDataException) { }
    Console.WriteLine("BookManager, PDF and DjVu checks passed.");
}
