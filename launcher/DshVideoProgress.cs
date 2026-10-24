using System;
using System.Diagnostics;
using System.IO;
using System.Globalization;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Animation;
using System.Windows.Shell;
using System.Windows.Threading;

// Independent video-backed startup progress window. Compile with
// PresentationFramework, PresentationCore, and WindowsBase loaded.
public static class DshProgress
{
    private static readonly object Sync = new object();
    private static DshVideoSession current;
    private static int mediaOpenCount;
    private static int loopCount;
    private static int mediaFailed;
    private static int isFallback;
    private static int isRunning;
    private static long currentPositionBits;
    private static IntPtr windowHandle;
    private static string currentStage = String.Empty;
    private static int currentPercent;
    private static Stopwatch showClock;
    public static double WindowVisibleMilliseconds { get; internal set; }
    public static double MediaOpenMilliseconds { get; internal set; }
    public static double FirstFrameEstimateMilliseconds { get; internal set; }
    public static bool ReducedMotion { get; internal set; }
    public static double LayoutScale { get; internal set; }
    internal static double ShowElapsed { get { return showClock == null ? 0 : showClock.Elapsed.TotalMilliseconds; } }

    public static int MediaOpenCount { get { return Interlocked.CompareExchange(ref mediaOpenCount, 0, 0); } }
    public static int LoopCount { get { return Interlocked.CompareExchange(ref loopCount, 0, 0); } }
    public static bool MediaFailed { get { return Interlocked.CompareExchange(ref mediaFailed, 0, 0) != 0; } }
    public static bool IsFallback { get { return Interlocked.CompareExchange(ref isFallback, 0, 0) != 0; } }
    public static bool IsRunning { get { return Interlocked.CompareExchange(ref isRunning, 0, 0) != 0; } }
    public static IntPtr WindowHandle { get { lock (Sync) return windowHandle; } }
    public static string CurrentStage { get { lock (Sync) return currentStage; } }
    public static int CurrentPercent { get { return Interlocked.CompareExchange(ref currentPercent, 0, 0); } }
    public static double CurrentPositionSeconds
    {
        get { return BitConverter.Int64BitsToDouble(Interlocked.Read(ref currentPositionBits)); }
    }

    public static DshProgressSnapshot Snapshot()
    {
        return new DshProgressSnapshot(MediaOpenCount, LoopCount, MediaFailed, IsFallback,
            CurrentPositionSeconds, IsRunning);
    }

    public static bool Show(string title, string stage, string videoPath, string posterPath)
    {
        DshVideoSession session;
        bool create = false;
        lock (Sync)
        {
            session = current;
            if (session == null || !session.IsThreadAlive)
            {
                Interlocked.Exchange(ref mediaOpenCount, 0);
                Interlocked.Exchange(ref loopCount, 0);
                Interlocked.Exchange(ref mediaFailed, 0);
                Interlocked.Exchange(ref isFallback, 0);
                Interlocked.Exchange(ref isRunning, 0);
                Interlocked.Exchange(ref currentPositionBits, BitConverter.DoubleToInt64Bits(0.0));
                Interlocked.Exchange(ref currentPercent, 0);
                lock (Sync)
                {
                    currentStage = stage ?? String.Empty;
                    windowHandle = IntPtr.Zero;
                }
                session = new DshVideoSession(title, stage, videoPath, posterPath);
                showClock = Stopwatch.StartNew();
                WindowVisibleMilliseconds = -1;
                MediaOpenMilliseconds = -1;
                FirstFrameEstimateMilliseconds = -1;
                current = session;
                create = true;
            }
        }

        if (!create)
        {
            SetStage(CurrentPercent, stage);
            return StartSession(session);
        }
        return StartSession(session);
    }

    private static bool StartSession(DshVideoSession session)
    {
        bool ready = session.StartAndWait(8000);
        if (!ready)
        {
            lock (Sync)
            {
                if (Object.ReferenceEquals(current, session))
                {
                    current = null;
                    ResetDiagnosticsLocked();
                }
            }
            session.Close();
        }
        return ready;
    }

    private static void ResetDiagnosticsLocked()
    {
        Interlocked.Exchange(ref mediaOpenCount, 0);
        Interlocked.Exchange(ref loopCount, 0);
        Interlocked.Exchange(ref mediaFailed, 0);
        Interlocked.Exchange(ref isFallback, 0);
        Interlocked.Exchange(ref isRunning, 0);
        Interlocked.Exchange(ref currentPositionBits, BitConverter.DoubleToInt64Bits(0.0));
        Interlocked.Exchange(ref currentPercent, 0);
        currentStage = String.Empty;
        windowHandle = IntPtr.Zero;
    }

    public static void SetStage(int percent, string stage)
    {
        DshVideoSession session;
        lock (Sync)
        {
            session = current;
            if (session != null)
            {
                Interlocked.Exchange(ref currentPercent, percent < 0 ? 0 : (percent > 100 ? 100 : percent));
                currentStage = stage ?? String.Empty;
            }
        }
        if (session != null)
        {
            session.SetStage(percent, stage);
        }
    }

    public static void Close()
    {
        DshVideoSession session;
        lock (Sync)
        {
            session = current;
            current = null;
            ResetDiagnosticsLocked();
        }
        if (session != null) session.Close();
    }

    internal static void SetRunning(DshVideoSession session, bool value)
    {
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session))
                Interlocked.Exchange(ref isRunning, value ? 1 : 0);
        }
    }
    internal static void SetWindowHandle(DshVideoSession session, IntPtr value)
    {
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session)) windowHandle = value;
        }
    }
    internal static void OnMediaOpened(DshVideoSession session)
    {
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session)) Interlocked.Increment(ref mediaOpenCount);
        }
    }
    internal static void OnMediaEnded(DshVideoSession session)
    {
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session)) Interlocked.Increment(ref loopCount);
        }
    }
    internal static void OnMediaFailed(DshVideoSession session)
    {
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session))
            {
                Interlocked.Exchange(ref mediaFailed, 1);
                Interlocked.Exchange(ref isFallback, 1);
            }
        }
    }
    internal static void OnFallback(DshVideoSession session)
    {
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session)) Interlocked.Exchange(ref isFallback, 1);
        }
    }
    internal static void SetPosition(DshVideoSession session, double seconds)
    {
        if (Double.IsNaN(seconds) || Double.IsInfinity(seconds) || seconds < 0) seconds = 0;
        lock (Sync)
        {
            if (Object.ReferenceEquals(current, session))
                Interlocked.Exchange(ref currentPositionBits, BitConverter.DoubleToInt64Bits(seconds));
        }
    }
}

public sealed class DshProgressSnapshot
{
    public int MediaOpenCount { get; private set; }
    public int LoopCount { get; private set; }
    public bool MediaFailed { get; private set; }
    public bool IsFallback { get; private set; }
    public double CurrentPositionSeconds { get; private set; }
    public bool IsRunning { get; private set; }

    internal DshProgressSnapshot(int opens, int loops, bool failed, bool fallback, double position, bool running)
    {
        MediaOpenCount = opens;
        LoopCount = loops;
        MediaFailed = failed;
        IsFallback = fallback;
        CurrentPositionSeconds = position;
        IsRunning = running;
    }
}

internal sealed class DshVideoSession
{
    private readonly object gate = new object();
    private readonly string title;
    private readonly string stage;
    private readonly string videoPath;
    private readonly string posterPath;
    private readonly ManualResetEvent ready = new ManualResetEvent(false);
    private readonly ManualResetEvent finished = new ManualResetEvent(false);
    private Thread thread;
    private Dispatcher dispatcher;
    private DshVideoWindow window;
    private int started;
    private int closeRequested;
    private int readyResult;
    private int windowClosed;

    internal DshVideoSession(string title, string stage, string videoPath, string posterPath)
    {
        this.title = String.IsNullOrWhiteSpace(title) ? "DeepSeek Harness" : title;
        this.stage = stage ?? String.Empty;
        this.videoPath = videoPath ?? String.Empty;
        this.posterPath = posterPath ?? String.Empty;
    }

    internal bool IsThreadAlive
    {
        get
        {
            lock (gate)
            {
                if (Interlocked.CompareExchange(ref closeRequested, 0, 0) != 0 ||
                    Interlocked.CompareExchange(ref windowClosed, 0, 0) != 0) return false;
                return started == 0 || (thread != null && thread.IsAlive);
            }
        }
    }

    internal bool StartAndWait(int timeoutMilliseconds)
    {
        lock (gate)
        {
            if (started == 0)
            {
                started = 1;
                thread = new Thread(Run);
                thread.Name = "DshVideoProgressWindow";
                thread.IsBackground = true;
                thread.SetApartmentState(ApartmentState.STA);
                try { thread.Start(); }
                catch
                {
                    started = 2;
                    ready.Set();
                    finished.Set();
                    return false;
                }
            }
        }
        return WaitUntilReady(timeoutMilliseconds);
    }

    internal bool WaitUntilReady(int timeoutMilliseconds)
    {
        if (!ready.WaitOne(timeoutMilliseconds)) return false;
        return Interlocked.CompareExchange(ref readyResult, 0, 0) != 0 &&
            Interlocked.CompareExchange(ref closeRequested, 0, 0) == 0 &&
            Interlocked.CompareExchange(ref windowClosed, 0, 0) == 0;
    }

    private void Run()
    {
        try
        {
            dispatcher = Dispatcher.CurrentDispatcher;
            DshVideoWindow created = new DshVideoWindow(this, title, stage, videoPath, posterPath);
            window = created;
            created.ContentRendered += delegate(object sender, EventArgs args)
            {
                if (created.IsVisible && Interlocked.CompareExchange(ref closeRequested, 0, 0) == 0)
                {
                    Interlocked.Exchange(ref readyResult, 1);
                    DshProgress.SetRunning(this, true);
                    DshProgress.WindowVisibleMilliseconds = DshProgress.ShowElapsed;
                    created.SetStage(DshProgress.CurrentPercent, DshProgress.CurrentStage);
                    try { DshProgress.SetWindowHandle(this, new WindowInteropHelper(created).Handle); } catch { }
                }
                ready.Set();
            };
            created.Closed += delegate(object sender, EventArgs args)
            {
                Interlocked.Exchange(ref windowClosed, 1);
                DshProgress.SetRunning(this, false);
                DshProgress.SetWindowHandle(this, IntPtr.Zero);
                ready.Set();
                try { created.StopAndRelease(); } catch { }
                try { dispatcher.BeginInvokeShutdown(DispatcherPriority.Send); } catch { }
            };
            if (Interlocked.CompareExchange(ref closeRequested, 0, 0) != 0)
            {
                ready.Set();
                return;
            }
            created.Show();
            if (Interlocked.CompareExchange(ref closeRequested, 0, 0) != 0)
            {
                created.Close();
                ready.Set();
                return;
            }
            Dispatcher.Run();
        }
        catch
        {
            DshProgress.SetRunning(this, false);
            ready.Set();
        }
        finally
        {
            DshVideoWindow cleanup = window;
            if (cleanup != null)
            {
                try { cleanup.StopAndRelease(); } catch { }
            }
            window = null;
            dispatcher = null;
            DshProgress.SetRunning(this, false);
            DshProgress.SetWindowHandle(this, IntPtr.Zero);
            finished.Set();
        }
    }

    internal void SetStage(int percent, string value)
    {
        DshVideoWindow target = window;
        Dispatcher targetDispatcher = dispatcher;
        if (target == null || targetDispatcher == null || targetDispatcher.HasShutdownStarted) return;
        int clamped = percent < 0 ? 0 : (percent > 100 ? 100 : percent);
        string safeStage = value ?? String.Empty;
        try
        {
            targetDispatcher.BeginInvoke(DispatcherPriority.Normal, new Action(delegate
            {
                if (!targetDispatcher.HasShutdownStarted) target.SetStage(clamped, safeStage);
            }));
        }
        catch { }
    }

    internal void Close()
    {
        Interlocked.Exchange(ref closeRequested, 1);
        Dispatcher targetDispatcher = dispatcher;
        DshVideoWindow targetWindow = window;
        if (targetDispatcher != null && !targetDispatcher.HasShutdownStarted)
        {
            if (targetDispatcher.CheckAccess())
            {
                try { if (targetWindow != null && targetWindow.IsVisible) targetWindow.Close(); }
                catch { }
                return;
            }
            try
            {
                targetDispatcher.BeginInvoke(DispatcherPriority.Send, new Action(delegate
                {
                    try
                    {
                        if (targetWindow != null && targetWindow.IsVisible) targetWindow.Close();
                        else if (targetWindow == null && !targetDispatcher.HasShutdownStarted)
                            targetDispatcher.BeginInvokeShutdown(DispatcherPriority.Send);
                    }
                    catch { }
                }));
            }
            catch { }
        }
        else if (thread == null || !thread.IsAlive)
        {
            ready.Set();
            finished.Set();
        }
        // Do not wait on the UI thread. The background STA exits after Closed.
        finished.WaitOne(5000);
    }
}

internal sealed class DshVideoWindow : Window
{
    private readonly DshVideoSession owner;
    private MediaElement media;
    private readonly Image poster;
    private readonly TextBlock stageText, elapsedText, percentText;
    private readonly Border fill;
    private readonly DispatcherTimer timer;
    private readonly Stopwatch elapsed = Stopwatch.StartNew();
    private readonly bool reduced, staticPreview;
    private bool opened, released, firstFrame;
    private int lastElapsedSecond = -1;
    private readonly TranslateTransform stageOffset = new TranslateTransform();
    private readonly RotateTransform loadingRotation = new RotateTransform(0,6,6);

    private static Color ColorOf(string value) { return (Color)ColorConverter.ConvertFromString(value); }
    private static SolidColorBrush Ink(string value) { SolidColorBrush b = new SolidColorBrush(ColorOf(value)); b.Freeze(); return b; }
    private static bool Flag(string name, bool fallback) {
        string value = Environment.GetEnvironmentVariable(name);
        if (value == "1" || String.Equals(value, "true", StringComparison.OrdinalIgnoreCase)) return true;
        if (value == "0" || String.Equals(value, "false", StringComparison.OrdinalIgnoreCase)) return false;
        return fallback;
    }
    private static FontFamily Font(bool chinese) {
        return new FontFamily(chinese ? "Microsoft YaHei UI, Microsoft YaHei" : "Segoe UI Variable, Segoe UI");
    }
    internal DshVideoWindow(DshVideoSession session, string title, string initialStage, string videoPath, string posterPath)
    {
        owner = session;
        Title = title;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = false;
        ShowInTaskbar = false; ShowActivated = false; Topmost = false;
        Background = Ink("#0A0F1E");
        UseLayoutRounding = true; SnapsToDevicePixels = true;
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
        TextOptions.SetTextRenderingMode(this, TextRenderingMode.ClearType);
        reduced = Flag("DSH_LAUNCHER_TEST_REDUCED_MOTION", !SystemParameters.ClientAreaAnimation);
        staticPreview = String.Equals(Environment.GetEnvironmentVariable("DSH_LAUNCHER_TEST_PRESENTATION"), "static", StringComparison.OrdinalIgnoreCase);
        DshProgress.ReducedMotion = reduced;
        bool square = Flag("DSH_LAUNCHER_TEST_WIN10", Environment.OSVersion.Version.Build < 22000);
        double scale = 1, requested;
        if (Double.TryParse(Environment.GetEnvironmentVariable("DSH_LAUNCHER_TEST_SCALE"), NumberStyles.Float, CultureInfo.InvariantCulture, out requested)
            && requested >= 1 && requested <= 2)
            scale = requested / DshDpi.NativeScale();
        Rect work = SystemParameters.WorkArea;
        scale = Math.Min(scale, Math.Min((work.Width - 32) / 760.0, (work.Height - 32) / 479.0));
        scale = Math.Max(.35, scale);
        DshProgress.LayoutScale = scale;
        Width = 760 * scale; Height = 479 * scale;
        Left = work.Left + (work.Width - Width) / 2; Top = work.Top + (work.Height - Height) / 2;
        WindowChrome.SetWindowChrome(this, new WindowChrome {
            CaptionHeight = 0, ResizeBorderThickness = new Thickness(0),
            GlassFrameThickness = new Thickness(1), UseAeroCaptionButtons = false,
            CornerRadius = new CornerRadius(0)
        });
        SourceInitialized += delegate {
            IntPtr h = new WindowInteropHelper(this).Handle;
            int corners = square ? 1 : 2, policy = 2, borderColor = -2;
            try { DwmSetWindowAttribute(h, 33, ref corners, 4); DwmSetWindowAttribute(h, 2, ref policy, 4);
                DwmSetWindowAttribute(h,34,ref borderColor,4); } catch { }
        };
        Viewbox view = new Viewbox { Stretch = Stretch.Fill };
        Grid scene = new Grid { Width = 760, Height = 479, ClipToBounds = true };
        scene.Background = new LinearGradientBrush(ColorOf("#0A0F1E"), ColorOf("#121C33"), new Point(0,0), new Point(1,1));
        scene.RowDefinitions.Add(new RowDefinition { Height = new GridLength(427.5) });
        scene.RowDefinitions.Add(new RowDefinition { Height = new GridLength(51.5) });
        Grid visual = new Grid { ClipToBounds = true };
        poster = new Image { Stretch = Stretch.UniformToFill, Source = LoadImage(posterPath) };
        if (poster.Source != null) visual.Children.Add(poster);
        else {
            Image portrait = new Image { Source = LoadImage(Path.Combine(Path.GetDirectoryName(posterPath) ?? "", "whale-maid-static.png")),
                Height = 214, Width = 190, HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0,0,49,0), Stretch = Stretch.Uniform };
            visual.Children.Add(portrait);
        }
        // This movie is the selected startup presentation. Windows' UI
        // animation preference governs our transitions, not movie playback.
        if (!staticPreview) {
            media = new MediaElement { LoadedBehavior = MediaState.Manual, UnloadedBehavior = MediaState.Close,
                Stretch = Stretch.UniformToFill, IsMuted = true, Volume = 0, Opacity = 0, IsHitTestVisible = false };
            media.MediaOpened += OnOpened; media.MediaEnded += OnEnded; media.MediaFailed += OnFailed;
            visual.Children.Add(media);
        }
        // Native overlays stay sharp at high DPI and never restart on MediaEnded.
        Canvas overlays = new Canvas { IsHitTestVisible = false };
        LinearGradientBrush wordmarkInk = new LinearGradientBrush {
            StartPoint = new Point(0,0), EndPoint = new Point(1,.35) };
        wordmarkInk.GradientStops.Add(new GradientStop(ColorOf("#99C3FF"),0));
        wordmarkInk.GradientStops.Add(new GradientStop(ColorOf("#B8B5FF"),.55));
        wordmarkInk.GradientStops.Add(new GradientStop(ColorOf("#D9B8FF"),1));
        wordmarkInk.Freeze();
        Viewbox wordmark = new Viewbox { Width = 320, Height = 45, Stretch = Stretch.Uniform,
            StretchDirection = StretchDirection.DownOnly, Child = new TextBlock {
                Text = "DeepSeek Harness", FontFamily = new FontFamily("Segoe Script, Segoe UI"),
                FontSize = 32, FontWeight = FontWeights.Bold, Foreground = wordmarkInk } };
        Canvas.SetLeft(wordmark,123.5); Canvas.SetTop(wordmark,49);
        overlays.Children.Add(wordmark);
        Geometry arc = Geometry.Parse("M 6,1 A 5,5 0 1 1 1,6"); arc.Freeze();
        foreach (double y in new double[] { 425,465,505,545 }) {
            Grid spinner = new Grid { Width = 12, Height = 12 };
            spinner.Children.Add(new System.Windows.Shapes.Ellipse { Width = 10, Height = 10,
                Stroke = Ink("#526580"), StrokeThickness = 1.1, Opacity = .45 });
            spinner.Children.Add(new System.Windows.Shapes.Path { Data = arc, Stroke = Ink("#9EC8FF"),
                StrokeThickness = 1.2, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
                RenderTransform = loadingRotation });
            Canvas.SetLeft(spinner,744 * 760.0 / 1280 - 6);
            Canvas.SetTop(spinner,y * 427.5 / 720 - 6);
            overlays.Children.Add(spinner);
        }
        if (!staticPreview) {
            DoubleAnimation spin = new DoubleAnimation(0,360,TimeSpan.FromSeconds(1.2)) { RepeatBehavior = RepeatBehavior.Forever };
            Timeline.SetDesiredFrameRate(spin,30);
            loadingRotation.BeginAnimation(RotateTransform.AngleProperty,spin);
        }
        visual.Children.Add(overlays);
        scene.Children.Add(visual);

        // The selected movie contains its own brand scene. Keep actual service
        // status in the native footer without drawing over the movie.
        stageText = new TextBlock { Text = initialStage, FontFamily = Font(true), FontSize = 13,
            FontWeight = FontWeights.Normal, Foreground = Ink("#F4F7FF"), TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Bottom, RenderTransform = stageOffset, Margin = new Thickness(0,0,16,0) };

        Border footerSurface = new Border { Background = new LinearGradientBrush(ColorOf("#0E1629"),ColorOf("#121C33"),0) };
        Grid.SetRow(footerSurface,1); scene.Children.Add(footerSurface);
        Grid footer = new Grid { Margin = new Thickness(46,11,46,13) };
        footer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(3) });
        footer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1,GridUnitType.Star) });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid track = new Grid { Height = 3, ClipToBounds = true, Background = new SolidColorBrush(Color.FromArgb(35,143,162,196)) };
        LinearGradientBrush progressInk = new LinearGradientBrush {
            StartPoint = new Point(0,0), EndPoint = new Point(1,0) };
        progressInk.GradientStops.Add(new GradientStop(ColorOf("#4D6BFE"),0));
        progressInk.GradientStops.Add(new GradientStop(ColorOf("#8B73F6"),.55));
        progressInk.GradientStops.Add(new GradientStop(ColorOf("#C29BFF"),1));
        progressInk.Freeze();
        fill = new Border { HorizontalAlignment = HorizontalAlignment.Left, Width = 0, Height = 3,
            CornerRadius = new CornerRadius(1.5), Background = progressInk };
        track.Children.Add(fill); Grid.SetColumnSpan(track,2); footer.Children.Add(track);
        if (!reduced && !staticPreview) {
            System.Windows.Shapes.Rectangle sweep = new System.Windows.Shapes.Rectangle { Width = 72, Height = 3,
                Fill = new LinearGradientBrush(Color.FromArgb(0,244,247,255),Color.FromArgb(65,244,247,255),0), Opacity = .7 };
            TranslateTransform movement = new TranslateTransform(-80,0); sweep.RenderTransform = movement;
            fill.Child = new Grid { ClipToBounds = true }; ((Grid)fill.Child).Children.Add(sweep);
            DoubleAnimation shimmer = new DoubleAnimation(-80,668,TimeSpan.FromSeconds(1.8)) { RepeatBehavior = RepeatBehavior.Forever };
            Timeline.SetDesiredFrameRate(shimmer,30);
            movement.BeginAnimation(TranslateTransform.XProperty,shimmer);
        }
        elapsedText = new TextBlock { FontFamily = Font(false), FontSize = 12, Foreground = Ink("#8FA2C4"),
            VerticalAlignment = VerticalAlignment.Bottom, Visibility = Visibility.Hidden };
        percentText = new TextBlock { Text = "0%", FontFamily = Font(false), FontSize = 12,
            Foreground = Ink("#8FA2C4"), VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Right };
        StackPanel metrics = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Bottom };
        elapsedText.Margin = new Thickness(0,0,14,0);
        metrics.Children.Add(elapsedText); metrics.Children.Add(percentText);
        Grid.SetRow(stageText,1); Grid.SetRow(metrics,1); Grid.SetColumn(metrics,1);
        footer.Children.Add(stageText); footer.Children.Add(metrics); Grid.SetRow(footer,1); scene.Children.Add(footer);
        Border card = new Border { BorderBrush = new SolidColorBrush(Color.FromArgb(20,255,255,255)),
            BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(square ? 0 : 16), Child = scene };
        view.Child = card; Content = view;
        MouseLeftButtonDown += delegate(object sender, System.Windows.Input.MouseButtonEventArgs e) { try { DragMove(); } catch { } };
        timer = new DispatcherTimer(DispatcherPriority.Background,Dispatcher) { Interval = TimeSpan.FromMilliseconds(media == null ? 1000 : 100) };
        timer.Tick += OnTick; timer.Start();
        Loaded += delegate {
            if (media == null) return;
            if (!File.Exists(videoPath)) { DshProgress.OnFallback(owner); return; }
            try { media.Source = new Uri(Path.GetFullPath(videoPath)); media.Play(); }
            catch { OnFailed(null,null); }
        };
    }
    [System.Runtime.InteropServices.DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd,int attribute,ref int value,int size);
    private static BitmapImage LoadImage(string path) {
        if (!File.Exists(path)) return null;
        try { BitmapImage image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad;
            image.UriSource = new Uri(Path.GetFullPath(path)); image.EndInit(); image.Freeze(); return image; } catch { return null; }
    }
    internal void SetStage(int percent,string value) {
        if (released) return;
        if (stageText.Text != value) {
            stageText.Text = value;
            if (!reduced && !staticPreview) {
                stageText.BeginAnimation(UIElement.OpacityProperty,new DoubleAnimation(0,1,TimeSpan.FromMilliseconds(160)));
                stageOffset.BeginAnimation(TranslateTransform.YProperty,new DoubleAnimation(2,0,TimeSpan.FromMilliseconds(160)));
            }
        }
        double target = Math.Max(0,Math.Min(100,percent));
        percentText.Text = target.ToString("0",CultureInfo.InvariantCulture) + "%";
        double width = 666 * target / 100;
        if (!reduced && !staticPreview)
            fill.BeginAnimation(FrameworkElement.WidthProperty,new DoubleAnimation(fill.ActualWidth,width,TimeSpan.FromMilliseconds(200)) {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.HoldEnd });
        else { fill.BeginAnimation(FrameworkElement.WidthProperty,null); fill.Width = width; }

    }
    private void OnTick(object sender,EventArgs args) {
        if (released) return;
        int seconds = (int)elapsed.Elapsed.TotalSeconds;
        if (elapsed.Elapsed.TotalSeconds > 5 && seconds != lastElapsedSecond) {
            lastElapsedSecond = seconds;
            elapsedText.Visibility = Visibility.Visible;
            elapsedText.Text = "用时 " + (seconds / 60).ToString("00") + ":" + (seconds % 60).ToString("00");
        }
        if (opened && media != null) {
            try {
                double position = media.Position.TotalSeconds; DshProgress.SetPosition(owner,position);
                if (!firstFrame && position > 0) {
                    firstFrame = true; DshProgress.FirstFrameEstimateMilliseconds = DshProgress.ShowElapsed;
                    timer.Interval = TimeSpan.FromMilliseconds(500);
                }
            } catch { }
        }
    }
    private void OnOpened(object sender,RoutedEventArgs args) {
        if (released) return;
        opened = true; DshProgress.OnMediaOpened(owner); DshProgress.MediaOpenMilliseconds = DshProgress.ShowElapsed;
        if (reduced) media.Opacity = 1;
        else media.BeginAnimation(UIElement.OpacityProperty,new DoubleAnimation(0,1,TimeSpan.FromMilliseconds(120)));
        media.Play();
    }
    private void OnEnded(object sender,RoutedEventArgs args) {
        if (released) return; DshProgress.OnMediaEnded(owner);
        try { media.Position = TimeSpan.Zero; media.Play(); } catch { OnFailed(sender,null); }
    }
    private void OnFailed(object sender,ExceptionRoutedEventArgs args) {
        if (released) return; DshProgress.OnMediaFailed(owner); opened = false;
        if (media != null) { media.BeginAnimation(UIElement.OpacityProperty,null); media.Opacity = 0; try { media.Close(); } catch { } }
    }
    internal void StopAndRelease() {
        if (released) return; released = true; timer.Stop(); timer.Tick -= OnTick;
        loadingRotation.BeginAnimation(RotateTransform.AngleProperty,null);
        if (media != null) {
            media.MediaOpened -= OnOpened; media.MediaEnded -= OnEnded; media.MediaFailed -= OnFailed;
            try { media.Stop(); media.Close(); media.Source = null; } catch { }
        }
        DshProgress.SetPosition(owner,0);
    }
}
