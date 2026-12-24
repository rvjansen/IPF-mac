using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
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
    private bool pageTap;
    private readonly PageSwipe swipe = new();
    private readonly System.Diagnostics.Stopwatch slideClock = new();
    private double slideDistance;
    private readonly Windows.UI.ViewManagement.UISettings settings = new();
    private PdfDocument? pdf;
    private CancellationTokenSource? rendering;
    private CancellationTokenSource? indexing;
    private static readonly string Preference = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "crxview", "appearance.txt");

    private static readonly string SettingsFile = Path.Combine(Path.GetDirectoryName(Preference)!, "reading.txt");
    private ToggleMenuFlyoutItem[] Options => [PdfPairs, ScanPairs, BookPairs, SkipCover, Swipes, ForceSlide];
    private ToggleMenuFlyoutItem? pairing;
    private bool separateCover;
    private PageLayout Layout => new(book?.Topics.Count ?? 0, pairing?.IsChecked == true, separateCover);

    private void ChangeSettings(object sender, RoutedEventArgs args)
    {
        if (ReferenceEquals(sender, pairing)) Navigate(current, false);
        if (ReferenceEquals(sender, Swipes))
        {
            swipe.Reset();
            UpdatePan();
            DispatcherQueue.TryEnqueue(CenterViewport);
        }
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Preference)!);
            File.WriteAllLines(SettingsFile, Options.Select(o => $"{o.Name}={o.IsChecked}"));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            ToolTipService.SetToolTip(Appearance, "Reading settings could not be saved");
        }
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint hwnd);

    private void SizeWindow()
    {
        // Leave room for 77-column BookManager covers beside the sidebar.
        double scale = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
        var area = Microsoft.UI.Windowing.DisplayArea.GetFromWindowId(AppWindow.Id,
            Microsoft.UI.Windowing.DisplayAreaFallback.Nearest).WorkArea;
        int width = Math.Min((int)Math.Round(1060 * scale), area.Width);
        int height = Math.Min((int)Math.Round(680 * scale), area.Height);
        AppWindow.MoveAndResize(new Windows.Graphics.RectInt32(
            area.X + (area.Width - width) / 2, area.Y + (area.Height - height) / 2, width, height));
    }

    public MainWindow()
    {
        InitializeComponent();
        var icon = Path.Combine(AppContext.BaseDirectory, "CrxView.ico");
        if (File.Exists(icon)) AppWindow.SetIcon(icon);
        SizeWindow();
        // Selectable text can handle pointer events before they reach the viewport.
        SwipeViewport.AddHandler(UIElement.PointerPressedEvent, new PointerEventHandler(PagePressed), true);
        SwipeViewport.AddHandler(UIElement.TappedEvent, new TappedEventHandler(PageTapped), true);
        string choice = "Automatic";
        try
        {
            if (File.Exists(Preference)) choice = File.ReadAllText(Preference).Trim();
            if (File.Exists(SettingsFile))
            {
                var lines = File.ReadAllLines(SettingsFile);
                foreach (var option in Options)
                    option.IsChecked = lines.Contains($"{option.Name}=True") ||
                        (option.IsChecked && !lines.Contains($"{option.Name}=False"));
            }
            UpdatePan();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            System.Diagnostics.Debug.WriteLine(ex);
        }
        ApplyAppearance(choice == Mixed.Text ? Mixed : choice == "Dark" ? Dark : choice == "Light" ? Light : Automatic);
        Root.ActualThemeChanged += (_, _) =>
        {
            if (Automatic.IsChecked) ApplyAppearance(Automatic);
        };
        Closed += (_, _) =>
        {
            StopSlide();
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
        ToolTipService.SetToolTip(Appearance, $"Reading settings — {item.Text}");
        Root.RequestedTheme = item == Mixed || item == Dark ? ElementTheme.Dark :
            item == Light ? ElementTheme.Light : ElementTheme.Default;
        var theme = item == Automatic ? Root.ActualTheme : item == Dark ? ElementTheme.Dark : ElementTheme.Light;
        if (Paper.RequestedTheme == theme) return;
        Paper.RequestedTheme = theme;
        Previews.RequestedTheme = theme;
        if (Previews.ItemsSource != null)
        {
            syncing = true;
            Previews.ItemsSource = null;
            Populate();
        }
        if (book == null || current < 0 || TextMode.IsChecked == true || lifetime.IsCancellationRequested) return;
        if (pdf != null || book.Scan != null) Navigate(current, false);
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
            pairing = pdf != null ? PdfPairs : loaded.Scan != null ? ScanPairs :
                Path.GetExtension(path).Equals(".boo", StringComparison.OrdinalIgnoreCase) ? BookPairs : null;
            separateCover = loaded.Scan != null && SkipCover.IsChecked && loaded.Topics.Count > 1;
            syncing = true;
            Outline.IsEnabled = (pdf == null && loaded.Scan == null) || loaded.Bookmarks.Count > 0;
            Browse.SelectedItem = Outline.IsEnabled ? Outline : ThumbnailTab;
            Previews.ItemsSource = null;
            syncing = false;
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
            Navigate(separateCover ? 1 : book.Find("").FirstOrDefault()?.Index ?? 0);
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
            target.Bookmarks.AddRange(result.Bookmarks);
            Outline.IsEnabled = target.Bookmarks.Count > 0;
            if (Outline.IsEnabled && current == 0 && history.Count == 0 && Search.Text.Length == 0)
                Browse.SelectedItem = Outline;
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

    private static async Task<WriteableBitmap> Bitmap(Book source, Topic topic, PdfDocument? document,
        bool dark, int size, CancellationToken token)
    {
        Raster raster;
        if (document != null)
        {
            using var page = document.GetPage((uint)topic.Index);
            using var stream = new InMemoryRandomAccessStream();
            double scale = size / Math.Max(page.Size.Width, page.Size.Height);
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
        token.ThrowIfCancellationRequested();
        if (document == null && size < 2000)
            raster = await Task.Run(() => raster.Thumbnail(size), token);
        if (dark) await Task.Run(() => raster.ApplyNightMode(token), token);
        token.ThrowIfCancellationRequested();
        var image = new WriteableBitmap(raster.Width, raster.Height);
        using (var buffer = image.PixelBuffer.AsStream()) buffer.Write(raster.Pixels);
        image.Invalidate();
        return image;
    }

    private async Task RenderPage(Book source, Topic topic, PdfDocument? document, Image pageImage,
        TextBlock notice, RichTextBlock reading, CancellationToken token)
    {
        notice.Text = "Rendering page…";
        notice.Visibility = Visibility.Visible;
        try
        {
            var image = await Bitmap(source, topic, document, Paper.RequestedTheme == ElementTheme.Dark, 2000, token);
            if (token.IsCancellationRequested) return;
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(pageImage, topic.Title);
            pageImage.Source = image;
            pageImage.Visibility = Visibility.Visible;
            notice.Text = topic.Partial ? "Only the DjVu foreground layer is available." : "";
            notice.Visibility = topic.Partial ? Visibility.Visible : Visibility.Collapsed;
        }
        catch (Exception ex)
        {
            if (token.IsCancellationRequested) return;
            notice.Text = "Page image unavailable. " + ex.Message;
            reading.Visibility = Visibility.Visible;
        }
    }

    // Only one scan preview may hold a full-resolution raster at a time.
    private readonly SemaphoreSlim previewSlot = new(1);

    private void PreviewUnloaded(object sender, RoutedEventArgs args)
    {
        ClearPreview((Grid)sender);
    }

    private static void ClearPreview(Grid grid)
    {
        (grid.Tag as CancellationTokenSource)?.Cancel();
        grid.Tag = null;
        ((Image)grid.Children[1]).Source = null;
    }

    private void PreviewChanged(FrameworkElement sender, DataContextChangedEventArgs args)
    {
        if (sender.IsLoaded) LoadPreview((Grid)sender);
    }

    private void PreviewLoaded(object sender, RoutedEventArgs args) => LoadPreview((Grid)sender);

    private async void LoadPreview(Grid grid)
    {
        ClearPreview(grid);
        var label = (TextBlock)grid.Children[0];
        label.Text = "";
        if (grid.DataContext is not Topic topic || book is not Book source || lifetime.IsCancellationRequested) return;
        var document = pdf;
        if (separateCover && topic.Index == 0 && current != 0)
        {
            label.Text = topic.Title;
            return;
        }
        if (document == null && !topic.HasImage)
        {
            label.Text = string.Concat(topic.Parts.SelectMany(p => p.Text).Take(650));
            return;
        }
        using var request = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
        grid.Tag = request;
        var token = request.Token;
        try
        {
            await Task.Delay(100, token);
            await previewSlot.WaitAsync(token);
            try
            {
                bool dark = Paper.RequestedTheme == ElementTheme.Dark;
                var image = await Bitmap(source, topic, document, dark, 300, token);
                if (!token.IsCancellationRequested) ((Image)grid.Children[1]).Source = image;
            }
            finally { previewSlot.Release(); }
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            if (!token.IsCancellationRequested) label.Text = "Preview unavailable";
            System.Diagnostics.Debug.WriteLine(ex);
        }
        finally { if (grid.Tag == request) grid.Tag = null; }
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
        foreach (var text in new[] { Reading, RightReading })
        {
            if (Mono.IsChecked == true) text.FontFamily = new FontFamily("Consolas");
            else text.ClearValue(RichTextBlock.FontFamilyProperty);
        }
    }

    private void ResizeText(object sender, RoutedEventArgs args)
    {
        if (Scroll.ZoomMode == ZoomMode.Enabled ||
            (RightScroll.Visibility == Visibility.Visible && RightScroll.ZoomMode == ZoomMode.Enabled))
        {
            foreach (var pane in new[] { Scroll, RightScroll })
            {
                if (pane.Visibility != Visibility.Visible || pane.ZoomMode != ZoomMode.Enabled) continue;
                float zoom = pane.ZoomFactor * (ReferenceEquals(sender, Larger) ? 1.25f : 0.8f);
                pane.ChangeView(null, null, Math.Clamp(zoom, 1f, 5f), true);
            }
            return;
        }
        RightReading.FontSize = Reading.FontSize = Math.Clamp(Reading.FontSize + (ReferenceEquals(sender, Larger) ? 1 : -1), 11, 32);
        RightReading.LineHeight = Reading.LineHeight = Reading.FontSize * 1.5;
        RightHeading.FontSize = Heading.FontSize = Reading.FontSize + 10;
        Smaller.IsEnabled = Reading.FontSize > 11;
        Larger.IsEnabled = Reading.FontSize < 32;
    }

    private void Filter(object sender, TextChangedEventArgs args) => Populate();

    private void BrowseChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        if (!syncing) Populate();
    }

    private void ChoosePreview(object sender, SelectionChangedEventArgs args)
    {
        if (!syncing && Previews.SelectedItem is Topic topic) Navigate(topic.Index);
    }

    private void Populate()
    {
        if (book == null) return;
        syncing = true;
        Contents.Items.Clear();
        var query = Search.Text.Trim();
        bool previews = query.Length == 0 && Browse.SelectedItem == ThumbnailTab;
        Browse.Visibility = query.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        ListTitle.Visibility = Browse.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;
        Previews.Visibility = previews ? Visibility.Visible : Visibility.Collapsed;
        Contents.Visibility = previews ? Visibility.Collapsed : Visibility.Visible;
        Previews.ItemsSource = previews ? book.Topics : null;
        if (previews)
        {
            Previews.SelectedIndex = current;
            if (current >= 0) Previews.ScrollIntoView(book.Topics[current]);
            Count.Text = $"{book.Topics.Count} pages";
            syncing = false;
            return;
        }
        var rows = query.Length == 0 && book.Bookmarks.Count > 0 ? book.Bookmarks : book.Find(query);
        foreach (var t in rows)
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
        if (Sidebar.Visibility == Visibility.Visible && Previews.Visibility == Visibility.Visible &&
            Previews.Focus(FocusState.Programmatic)) return;
        if (Sidebar.Visibility == Visibility.Visible && Contents.SelectedItem is ListViewItem row &&
            row.Focus(FocusState.Programmatic)) return;
        Scroll.Focus(FocusState.Programmatic);
    }

    private void NavigateByKey(object sender, KeyRoutedEventArgs args)
    {
        if (book == null || Search.FocusState != FocusState.Unfocused ||
            Outline.FocusState == FocusState.Keyboard || ThumbnailTab.FocusState == FocusState.Keyboard) return;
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
        if (Search.Text.Trim().Length == 0 && (pairing != null || Previews.Visibility == Visibility.Visible))
        {
            Navigate(Layout.Start(current, step));
            return;
        }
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
        UpdatePan();
    }

    private void PagePressed(object sender, PointerRoutedEventArgs args)
    {
        pageTap = false;
        if (!args.GetCurrentPoint(SwipeViewport).Properties.IsLeftButtonPressed ||
            Reading.SelectedText.Length != 0 || RightReading.SelectedText.Length != 0) return;

        for (var element = args.OriginalSource as UIElement; element != null && element != SwipeViewport;
             element = VisualTreeHelper.GetParent(element) as UIElement)
        {
            if (element is Microsoft.UI.Xaml.Controls.Primitives.ScrollBar or
                Microsoft.UI.Xaml.Controls.Primitives.ButtonBase) return;
        }
        pageTap = true;
    }

    private void PageTapped(object sender, TappedRoutedEventArgs args)
    {
        if (!pageTap || !FitsWidth || current < 0) return;
        pageTap = false;
        int direction = args.GetPosition(SwipeViewport).X < SwipeViewport.ActualWidth / 2 ? -1 : 1;
        args.Handled = true;
        Navigate(Layout.Start(current, direction), direction: direction);
    }

    private bool CanTurn => Swipes.IsChecked && FitsWidth;

    private bool FitsWidth => Scroll.ZoomFactor <= 1 && Scroll.ScrollableWidth < 1 &&
        (RightScroll.Visibility != Visibility.Visible || RightScroll.ZoomFactor <= 1 && RightScroll.ScrollableWidth < 1);

    private void UpdatePan()
    {
        // Keep horizontal pans inside a zoomed scan, even at its edges.
        SwipeViewport.HorizontalScrollMode = !CanTurn
            ? ScrollMode.Disabled : ScrollMode.Enabled;
    }

    private void PageWheel(object sender, PointerRoutedEventArgs args)
    {
        var input = args.GetCurrentPoint(Article).Properties;
        if (!input.IsHorizontalMouseWheel || !CanTurn ||
            (args.KeyModifiers & (VirtualKeyModifiers.Control | VirtualKeyModifiers.Shift)) != 0) return;
        args.Handled = true;
        int direction = swipe.Wheel(input.MouseWheelDelta, Environment.TickCount64);
        if (direction != 0) Navigate(Layout.Start(current, direction), direction: direction);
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
            swipe.Scroll(0, false, false, Environment.TickCount64);
        else
            SwipeViewport.ChangeView(center, null, null, true);
    }

    private void SwipeChanged(object sender, ScrollViewerViewChangedEventArgs args)
    {
        if (SwipeViewport.ScrollableWidth <= 0) return;
        double distance = SwipeViewport.HorizontalOffset - SwipeViewport.ScrollableWidth / 2;
        bool canTurn = CanTurn && current >= 0;
        int direction = swipe.Scroll(distance, args.IsIntermediate, canTurn, Environment.TickCount64);
        if (args.IsIntermediate || Math.Abs(distance) < 1) return;
        CenterViewport();
        if (direction != 0) Navigate(Layout.Start(current, direction), direction: direction);
    }

    private void SlidePage(int direction)
    {
        if (direction == 0 || (!settings.AnimationsEnabled && !ForceSlide.IsChecked)) return;
        slideDistance = direction * SwipeViewport.ViewportWidth;
        PageTranslation.X = slideDistance;
        slideClock.Restart();
        CompositionTarget.Rendering += AdvanceSlide;
    }

    private void AdvanceSlide(object? sender, object args)
    {
        double remaining = 1 - slideClock.Elapsed.TotalMilliseconds / PageSwipe.SlideDuration;
        if (remaining <= 0) StopSlide();
        else PageTranslation.X = slideDistance * remaining * remaining;
    }

    private void StopSlide()
    {
        if (!slideClock.IsRunning) return;
        CompositionTarget.Rendering -= AdvanceSlide;
        slideClock.Reset();
        PageTranslation.X = 0;
    }

    private void Navigate(int index, bool remember = true, int direction = 0)
    {
        if (book == null || index < 0 || index >= book.Topics.Count) return;
        // A hyperlink can navigate on release before the enclosing page receives Tapped.
        pageTap = false;
        StopSlide();
        if (remember && current >= 0 && current != index) history.Push(current);
        current = index;
        rendering?.Cancel();
        int first = Layout.Start(index);
        bool paired = Layout.HasSecond(first);
        SecondColumn.Width = paired ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        RightScroll.Visibility = paired ? Visibility.Visible : Visibility.Collapsed;
        RightPageImage.Source = null;
        RightReading.Blocks.Clear();
        _ = DisplaySpread(book, first, paired, direction);
        bool zoom = Scroll.ZoomMode == ZoomMode.Enabled || (paired && RightScroll.ZoomMode == ZoomMode.Enabled);
        Mono.IsEnabled = !zoom;
        Smaller.IsEnabled = zoom || Reading.FontSize > 11;
        Larger.IsEnabled = zoom || Reading.FontSize < 32;
        UpdatePan();
        syncing = true;
        if (Previews.Visibility == Visibility.Visible)
        {
            Previews.SelectedIndex = index;
            Previews.ScrollIntoView(book.Topics[index]);
        }
        else
        {
            if (Contents.SelectedItem is not ListViewItem selected || (int)selected.Tag != index)
                Contents.SelectedItem = Contents.Items.OfType<ListViewItem>().FirstOrDefault(i => (int)i.Tag == index);
            if (Contents.SelectedItem != null) Contents.ScrollIntoView(Contents.SelectedItem);
        }
        syncing = false;
        Back.IsEnabled = history.Count > 0;
        Prev.IsEnabled = Layout.Start(index, -1) >= 0;
        Next.IsEnabled = Layout.Start(index, 1) >= 0;
    }

    private async Task DisplaySpread(Book source, int first, bool paired, int direction)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
        rendering = request;
        try
        {
            var left = DisplayTopic(source, first, Scroll, Article, Notice, PageImage, Heading, Reading, request.Token);
            var right = paired ? DisplayTopic(source, first + 1, RightScroll, RightArticle, RightNotice,
                RightPageImage, RightHeading, RightReading, request.Token) : Task.CompletedTask;
            await Task.WhenAll(left, right);
            if (!request.IsCancellationRequested) SlidePage(direction);
        }
        finally { if (rendering == request) rendering = null; }
    }

    private Task DisplayTopic(Book book, int index, ScrollViewer scroll, StackPanel article, TextBlock notice,
        Image pageImage, TextBlock heading, RichTextBlock reading, CancellationToken token)
    {
        var topic = book.Topics[index];
        notice.Visibility = pageImage.Visibility = Visibility.Collapsed;
        pageImage.Source = null;
        bool showPage = TextMode.IsChecked != true && (pdf != null || topic.HasImage);
        if (scroll.ZoomFactor != 1) scroll.ChangeView(0, 0, 1, true);
        scroll.ZoomMode = showPage ? ZoomMode.Enabled : ZoomMode.Disabled;
        scroll.HorizontalScrollBarVisibility = showPage ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled;
        heading.Visibility = reading.Visibility = showPage ? Visibility.Collapsed : Visibility.Visible;
        article.Padding = new Thickness(showPage ? 12 : 36);
        if (!showPage && topic.Parts.Count == 0 && (book.Scan != null || pdf != null))
        {
            notice.Text = "No readable text or supported image layer for this page.";
            notice.Visibility = Visibility.Visible;
        }
        heading.Text = topic.Title;
        reading.Blocks.Clear();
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
        reading.Blocks.Add(paragraph);
        scroll.ChangeView(null, 0, null, true);
        return showPage ? RenderPage(book, topic, pdf, pageImage, notice, reading, token) : Task.CompletedTask;
    }

    private void GoBack(object sender, RoutedEventArgs args)
    {
        if (history.TryPop(out int index)) Navigate(index, false);
    }
    private void PreviousTopic(object sender, RoutedEventArgs args) => Navigate(Layout.Start(current, -1));
    private void NextTopic(object sender, RoutedEventArgs args) => Navigate(Layout.Start(current, 1));
}
