using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Input;
using Windows.System;
using Windows.UI.Core;
using Windows.Storage.Pickers;
using Windows.Data.Pdf;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;
using Microsoft.UI.Xaml.Media.Imaging;
using System.Runtime.InteropServices.WindowsRuntime;

namespace CrxView;

public sealed partial class MainWindow : Window
{
    private readonly CancellationTokenSource lifetime = new();
    private readonly Stack<int> history = new();
    private Book? book;
    private int current = -1;
    private bool syncing;
    private readonly PageSwipe swipe = new();
    private readonly Storyboard slide = new();
    private readonly Windows.UI.ViewManagement.UISettings settings = new();
    private PdfDocument? pdf;
    private CancellationTokenSource? rendering;
    private CancellationTokenSource? indexing;
    private static readonly string Preference = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "crxview", "appearance.txt");

    public MainWindow()
    {
        InitializeComponent();
        string choice = "Automatic";
        try { if (File.Exists(Preference)) choice = File.ReadAllText(Preference).Trim(); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            System.Diagnostics.Debug.WriteLine(ex);
        }
        ApplyAppearance(choice == "Dark" ? Dark : choice == "Light" ? Light : Automatic);
        Root.ActualThemeChanged += (_, _) =>
        {
            if (Automatic.IsChecked) ApplyAppearance(Automatic);
        };
        Closed += (_, _) =>
        {
            lifetime.Cancel();
            book?.Dispose();
        };
    }

    private void SelectAppearance(object sender, RoutedEventArgs args)
    {
        var item = (RadioMenuFlyoutItem)sender;
        ApplyAppearance(item);
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Preference)!);
            File.WriteAllText(Preference, item.Text);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            ToolTipService.SetToolTip(Appearance, "Page appearance could not be saved");
        }
    }

    private void ApplyAppearance(RadioMenuFlyoutItem item)
    {
        item.IsChecked = true;
        ToolTipService.SetToolTip(Appearance, $"Page appearance — {item.Text}");
        var theme = item == Automatic ? Root.ActualTheme : item == Dark ? ElementTheme.Dark : ElementTheme.Light;
        if (Paper.RequestedTheme == theme) return;
        Paper.RequestedTheme = theme;
        if (book == null || current < 0 || TextMode.IsChecked == true || lifetime.IsCancellationRequested) return;
        var topic = book.Topics[current];
        if (pdf == null && !topic.HasImage) return;
        rendering?.Cancel();
        _ = RenderPage(book, topic, pdf);
    }

    private async void OpenBook(object sender, RoutedEventArgs args)
    {
        try
        {
            var picker = new FileOpenPicker();
            WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
            foreach (string ext in new[] { ".inf", ".hlp", ".boo", ".pdf", ".djvu", ".djv" })
                picker.FileTypeFilter.Add(ext);
            var file = await picker.PickSingleFileAsync();
            if (file != null) LoadBook(file.Path);
        }
        catch (Exception ex) { await ShowError(ex.Message); }
    }

    private async Task ShowError(string message)
    {
        if (lifetime.IsCancellationRequested) return;
        var dialog = new ContentDialog
        {
            XamlRoot = Content.XamlRoot, Title = "Couldn’t open the book",
            Content = message, CloseButtonText = "Close"
        };
        await dialog.ShowAsync();
    }

    internal async void LoadBook(string path)
    {
        OpenButton.IsEnabled = Welcome.IsEnabled = false;
        Busy.Visibility = Visibility.Visible;
        try
        {
            PdfDocument? document = null;
            Book loaded;
            if (Path.GetExtension(path).Equals(".pdf", StringComparison.OrdinalIgnoreCase))
            {
                var file = await StorageFile.GetFileFromPathAsync(Path.GetFullPath(path));
                document = await PdfDocument.LoadFromFileAsync(file);
                if (document.PageCount is 0 or > 65535) throw new InvalidDataException("Invalid PDF page count.");
                loaded = new(file.Name, Enumerable.Range(0, (int)document.PageCount)
                    .Select(i => new Topic(i, $"Page {i + 1}", 1, false, new())).ToList());
            }
            else loaded = await Reader.OpenAsync(path, lifetime.Token);
            if (lifetime.IsCancellationRequested) { loaded.Dispose(); return; }
            indexing?.Cancel();
            rendering?.Cancel();
            book?.Dispose();
            pdf = document;
            book = loaded;
            TextMode.IsChecked = false;
            TextMode.Visibility = document != null || loaded.Scan != null ? Visibility.Visible : Visibility.Collapsed;
            TextMode.IsEnabled = document == null;
            Search.PlaceholderText = document == null ? "Search entire book" : "Indexing PDF text…";
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(Search, Search.PlaceholderText);
            history.Clear();
            current = -1;
            BookTitle.Text = string.IsNullOrWhiteSpace(book.Title) ? Path.GetFileName(path) : book.Title;
            Title = BookTitle.Text + " — crxview";
            Welcome.Visibility = Visibility.Collapsed;
            SwipeViewport.Visibility = Visibility.Visible;
            Search.IsEnabled = FindButton.IsEnabled = true;
            Search.Text = "";
            Populate();
            Navigate(book.Find("").FirstOrDefault()?.Index ?? 0);
            // Wait for the first list item to be realized after opening a book.
            DispatcherQueue.TryEnqueue(() =>
            {
                if (lifetime.IsCancellationRequested || book != loaded || Search.FocusState != FocusState.Unfocused) return;
                FocusTopic();
            });
            if (document != null) _ = IndexPdf(path, loaded);
        }
        catch (OperationCanceledException) when (lifetime.IsCancellationRequested) { }
        catch (Exception ex) { await ShowError(ex.Message); }
        finally
        {
            if (!lifetime.IsCancellationRequested)
            {
                Busy.Visibility = Visibility.Collapsed;
                OpenButton.IsEnabled = Welcome.IsEnabled = true;
            }
        }
    }

    private async Task IndexPdf(string path, Book target)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
        indexing = request;
        try
        {
            using var result = await Reader.OpenAsync(path, request.Token);
            if (request.IsCancellationRequested || result.Topics.Count != target.Topics.Count) return;
            for (int i = 0; i < result.Topics.Count; i++)
                target.Topics[i].Parts.AddRange(result.Topics[i].Parts);
            TextMode.IsEnabled = target.Topics.Any(t => t.Parts.Count != 0);
            if (Search.Text.Length > 0) Populate();
        }
        catch (Exception ex)
        {
            // Windows can display PDFs outside the portable text reader's subset.
            System.Diagnostics.Debug.WriteLine(ex);
        }
        finally
        {
            if (indexing == request)
            {
                indexing = null;
                if (!request.IsCancellationRequested)
                {
                    Search.PlaceholderText = TextMode.IsEnabled ? "Search entire book" : "Page titles only";
                    Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(Search, Search.PlaceholderText);
                }
            }
        }
    }

    private void ChangeMode(object sender, RoutedEventArgs args) => Navigate(current, false);

    private async Task RenderPage(Book source, Topic topic, PdfDocument? document, int direction = 0)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
        rendering = request;
        var token = request.Token;
        Notice.Text = "Rendering page…";
        Notice.Visibility = Visibility.Visible;
        try
        {
            bool dark = Paper.RequestedTheme == ElementTheme.Dark;
            Raster raster;
            if (document != null)
            {
                using var page = document.GetPage((uint)topic.Index);
                using var stream = new InMemoryRandomAccessStream();
                double scale = 2000 / Math.Max(page.Size.Width, page.Size.Height);
                await page.RenderToStreamAsync(stream, new PdfPageRenderOptions
                {
                    DestinationWidth = (uint)Math.Max(1, page.Size.Width * scale),
                    DestinationHeight = (uint)Math.Max(1, page.Size.Height * scale)
                }).AsTask(token);
                stream.Seek(0);
                var decoder = await BitmapDecoder.CreateAsync(stream);
                var pixels = await decoder.GetPixelDataAsync(BitmapPixelFormat.Bgra8,
                    BitmapAlphaMode.Premultiplied, new BitmapTransform(),
                    ExifOrientationMode.IgnoreExifOrientation, ColorManagementMode.ColorManageToSRgb);
                raster = new((int)decoder.PixelWidth, (int)decoder.PixelHeight, pixels.DetachPixelData());
            }
            else
            {
                raster = await Task.Run(() => Reader.RenderScan(source, topic.Index, token));
            }
            if (dark) await Task.Run(() => raster.ApplyNightMode(token), token);
            if (token.IsCancellationRequested) return;
            var image = new WriteableBitmap(raster.Width, raster.Height);
            using (var buffer = image.PixelBuffer.AsStream()) buffer.Write(raster.Pixels);
            image.Invalidate();
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(PageImage, topic.Title);
            PageImage.Source = image;
            PageImage.Visibility = Visibility.Visible;
            Notice.Text = topic.Partial ? "Only the DjVu foreground layer is available." : "";
            Notice.Visibility = topic.Partial ? Visibility.Visible : Visibility.Collapsed;
        }
        catch (Exception ex)
        {
            if (token.IsCancellationRequested) return;
            Notice.Text = "Page image unavailable. " + ex.Message;
            Reading.Visibility = Visibility.Visible;
        }
        finally { if (rendering == request) rendering = null; }
        if (!token.IsCancellationRequested) SlidePage(direction);
    }

    private void ToggleSidebar(object sender, RoutedEventArgs args) =>
        Sidebar.Visibility = Sidebar.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;

    private void FocusSearch(object sender, RoutedEventArgs args)
    {
        Sidebar.Visibility = Visibility.Visible;
        Search.Focus(FocusState.Programmatic);
        Search.SelectAll();
    }

    private void ToggleFont(object sender, RoutedEventArgs args)
    {
        if (Mono.IsChecked == true) Reading.FontFamily = new FontFamily("Consolas");
        else Reading.ClearValue(RichTextBlock.FontFamilyProperty);
    }

    private void ResizeText(object sender, RoutedEventArgs args)
    {
        if (Scroll.ZoomMode == ZoomMode.Enabled)
        {
            float zoom = Scroll.ZoomFactor * (ReferenceEquals(sender, Larger) ? 1.25f : 0.8f);
            Scroll.ChangeView(null, null, Math.Clamp(zoom, 1f, 5f), true);
            return;
        }
        Reading.FontSize = Math.Clamp(Reading.FontSize + (ReferenceEquals(sender, Larger) ? 1 : -1), 11, 32);
        Reading.LineHeight = Reading.FontSize * 1.5;
        Heading.FontSize = Reading.FontSize + 10;
        Smaller.IsEnabled = Reading.FontSize > 11;
        Larger.IsEnabled = Reading.FontSize < 32;
    }

    private void Filter(object sender, TextChangedEventArgs args) => Populate();

    private void Populate()
    {
        if (book == null) return;
        syncing = true;
        Contents.Items.Clear();
        var query = Search.Text.Trim();
        foreach (var t in book.Find(query))
        {
            var row = new ListViewItem
            {
                Tag = t.Index,
                MinHeight = 30,
                Padding = new Thickness(10, 0, 8, 0),
                Content = new TextBlock
                {
                    Text = t.Title, TextWrapping = TextWrapping.Wrap,
                    FontSize = 13,
                    Margin = new Thickness(query.Length == 0 ? Math.Clamp(t.Level - 1, 0, 6) * 12 : 0, 4, 0, 4)
                }
            };
            Contents.Items.Add(row);
            if (current == t.Index) Contents.SelectedItem = row;
        }
        ListTitle.Text = query.Length == 0 ? "Contents" :
            Contents.Items.Count == 0 ? "No matching topics" : "Search results";
        Count.Text = query.Length == 0 ? $"{Contents.Items.Count} visible" : $"{Contents.Items.Count} matches";
        syncing = false;
    }

    private void FocusTopic()
    {
        if (Sidebar.Visibility == Visibility.Visible && Contents.SelectedItem is ListViewItem row &&
            row.Focus(FocusState.Programmatic)) return;
        Scroll.Focus(FocusState.Programmatic);
    }

    private void NavigateByKey(object sender, KeyRoutedEventArgs args)
    {
        if (book == null || Search.FocusState != FocusState.Unfocused) return;
        int step = args.Key switch
        {
            VirtualKey.Down or VirtualKey.Right or VirtualKey.PageDown => 1,
            VirtualKey.Up or VirtualKey.Left or VirtualKey.PageUp => -1,
            _ => 0
        };
        static bool Down(VirtualKey key) =>
            (InputKeyboardSource.GetKeyStateForCurrentThread(key) & CoreVirtualKeyStates.Down) != 0;
        if (step == 0 || Down(VirtualKey.Shift) || Down(VirtualKey.Control) || Down(VirtualKey.Menu) ||
            Down(VirtualKey.LeftWindows) || Down(VirtualKey.RightWindows)) return;

        args.Handled = true;
        int next = Contents.SelectedIndex + step;
        if (Contents.SelectedIndex < 0 && step < 0) next = Contents.Items.Count - 1;
        if (next < 0 || next >= Contents.Items.Count) return;
        Contents.SelectedIndex = next;
        FocusTopic();
    }

    private void SelectTopic(object sender, SelectionChangedEventArgs args)
    {
        if (!syncing && Contents.SelectedItem is ListViewItem { Tag: int index }) Navigate(index);
    }

    private void PageViewChanged(object sender, ScrollViewerViewChangedEventArgs args)
    {
        // Keep horizontal pans inside a zoomed scan, even at its edges.
        SwipeViewport.HorizontalScrollMode = Scroll.ZoomFactor > 1 || Scroll.ScrollableWidth >= 1
            ? ScrollMode.Disabled : ScrollMode.Enabled;
    }

    private void PageWheel(object sender, PointerRoutedEventArgs args)
    {
        var input = args.GetCurrentPoint(Article).Properties;
        if (!input.IsHorizontalMouseWheel || Scroll.ZoomFactor > 1 || Scroll.ScrollableWidth >= 1 ||
            (args.KeyModifiers & (VirtualKeyModifiers.Control | VirtualKeyModifiers.Shift)) != 0) return;
        args.Handled = true;
        int direction = swipe.Wheel(input.MouseWheelDelta, Environment.TickCount64);
        if (direction != 0) Navigate(current + direction, direction: direction);
    }

    private void ResizeViewport(object sender, SizeChangedEventArgs args)
    {
        swipe.Reset();
        DispatcherQueue.TryEnqueue(CenterViewport);
    }

    private void CenterViewport()
    {
        if (lifetime.IsCancellationRequested || SwipeViewport.ScrollableWidth <= 0) return;
        double center = SwipeViewport.ScrollableWidth / 2;
        if (Math.Abs(SwipeViewport.HorizontalOffset - center) < 1)
            swipe.Finish(0, false);
        else
            SwipeViewport.ChangeView(center, null, null, true);
    }

    private void SwipeChanged(object sender, ScrollViewerViewChangedEventArgs args)
    {
        if (args.IsIntermediate || SwipeViewport.ScrollableWidth <= 0) return;
        double distance = SwipeViewport.HorizontalOffset - SwipeViewport.ScrollableWidth / 2;
        bool canTurn = Scroll.ZoomFactor <= 1 && Scroll.ScrollableWidth < 1 && current >= 0;
        int direction = swipe.Finish(distance, canTurn);
        if (Math.Abs(distance) < 1) return;
        CenterViewport();
        if (direction != 0) Navigate(current + direction, direction: direction);
    }

    private void SlidePage(int direction)
    {
        if (direction == 0 || !settings.AnimationsEnabled) return;
        slide.Stop();
        slide.Children.Clear();
        var motion = new DoubleAnimation
        {
            From = direction * SwipeViewport.ViewportWidth,
            To = 0,
            Duration = new Duration(TimeSpan.FromMilliseconds(220)),
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
            FillBehavior = FillBehavior.Stop
        };
        Storyboard.SetTarget(motion, PageTranslation);
        Storyboard.SetTargetProperty(motion, "X");
        slide.Children.Add(motion);
        slide.Begin();
    }

    private void Navigate(int index, bool remember = true, int direction = 0)
    {
        if (book == null || index < 0 || index >= book.Topics.Count) return;
        slide.Stop();
        if (remember && current >= 0 && current != index) history.Push(current);
        current = index;
        var topic = book.Topics[index];
        rendering?.Cancel();
        Notice.Visibility = PageImage.Visibility = Visibility.Collapsed;
        PageImage.Source = null;
        bool showPage = TextMode.IsChecked != true && (pdf != null || topic.HasImage);
        if (Scroll.ZoomFactor != 1) Scroll.ChangeView(0, 0, 1, true);
        Scroll.ZoomMode = showPage ? ZoomMode.Enabled : ZoomMode.Disabled;
        Scroll.HorizontalScrollBarVisibility = showPage ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled;
        Mono.IsEnabled = !showPage;
        Smaller.IsEnabled = showPage || Reading.FontSize > 11;
        Larger.IsEnabled = showPage || Reading.FontSize < 32;
        Heading.Visibility = Reading.Visibility = showPage ? Visibility.Collapsed : Visibility.Visible;
        Article.Padding = new Thickness(showPage ? 12 : 36);
        if (showPage) _ = RenderPage(book, topic, pdf, direction);
        else if (topic.Parts.Count == 0 && (book.Scan != null || pdf != null))
        {
            Notice.Text = "No readable text or supported image layer for this page.";
            Notice.Visibility = Visibility.Visible;
        }
        Heading.Text = topic.Title;
        Reading.Blocks.Clear();
        var paragraph = new Paragraph();
        foreach (var part in topic.Parts)
        {
            var run = new Run { Text = part.Text };
            if (part.Fixed) run.FontFamily = new FontFamily("Consolas");
            if (part.Target >= 0 && part.Target < book.Topics.Count)
            {
                var link = new Hyperlink();
                link.Inlines.Add(run);
                link.Click += (_, _) => Navigate(part.Target);
                paragraph.Inlines.Add(link);
            }
            else paragraph.Inlines.Add(run);
        }
        Reading.Blocks.Add(paragraph);
        Scroll.ChangeView(null, 0, null, true);
        syncing = true;
        Contents.SelectedItem = Contents.Items.OfType<ListViewItem>().FirstOrDefault(i => (int)i.Tag == index);
        if (Contents.SelectedItem != null) Contents.ScrollIntoView(Contents.SelectedItem);
        syncing = false;
        Back.IsEnabled = history.Count > 0;
        Prev.IsEnabled = index > 0;
        Next.IsEnabled = index + 1 < book.Topics.Count;
        if (!showPage) SlidePage(direction);
    }

    private void GoBack(object sender, RoutedEventArgs args)
    {
        if (history.TryPop(out int index)) Navigate(index, false);
    }
    private void PreviousTopic(object sender, RoutedEventArgs args) => Navigate(current - 1);
    private void NextTopic(object sender, RoutedEventArgs args) => Navigate(current + 1);
}
