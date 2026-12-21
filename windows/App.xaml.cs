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
        if (Environment.GetCommandLineArgs() is [_, var file]) window.LoadBook(file);
    }
}
