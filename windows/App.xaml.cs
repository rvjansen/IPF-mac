using Microsoft.UI.Xaml;

namespace CrxView;

public partial class App : Application
{
    private MainWindow? window;
    public App() => InitializeComponent();

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        window = new MainWindow();
        window.Activate();
        var argsList = Environment.GetCommandLineArgs();
        if (argsList is [_, var file]) window.LoadBook(file);
        else if (argsList.Length == 1)
        {
            var guide = Path.Combine(AppContext.BaseDirectory, "README.inf");
            if (File.Exists(guide)) window.LoadBook(guide);
        }
    }
}
