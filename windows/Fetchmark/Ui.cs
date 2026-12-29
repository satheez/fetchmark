using System.Collections.Specialized;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Threading;

namespace Fetchmark;

public abstract class Observable : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    protected void Raise([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    protected bool Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value;
        Raise(name);
        return true;
    }
}

public sealed class Command(Action<object?> run, Func<object?, bool>? can = null) : ICommand
{
    public Command(Action run) : this(_ => run()) { }
    public Command(Action run, Func<object?, bool> can) : this(_ => run(), can) { }

    public event EventHandler? CanExecuteChanged
    {
        add => CommandManager.RequerySuggested += value;
        remove => CommandManager.RequerySuggested -= value;
    }

    public bool CanExecute(object? parameter) => can?.Invoke(parameter) ?? true;
    public void Execute(object? parameter) => run(parameter);
}

/// <summary>Something a list or drop-down can offer.</summary>
public interface IChoice
{
    string Id { get; }
}

/// <summary>`local:Pick.Id="{Binding …}"`: the id of the chosen item in a list or drop-down. SelectedValue loses its item
/// when the list is replaced (another video, another language); this picks it again from the new list.</summary>
public static class Pick
{
    public static readonly DependencyProperty IdProperty = DependencyProperty.RegisterAttached("Id", typeof(string), typeof(Pick),
        new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.BindsTwoWayByDefault, (d, _) => { if (d is Selector s) { Watch(s); Show(s); } }));
    static readonly DependencyProperty WatchedProperty = DependencyProperty.RegisterAttached("Watched", typeof(bool), typeof(Pick), new PropertyMetadata(false));

    public static string? GetId(DependencyObject d) => (string?)d.GetValue(IdProperty);
    public static void SetId(DependencyObject d, string? value) => d.SetValue(IdProperty, value);

    static void Watch(Selector list)
    {
        if ((bool)list.GetValue(WatchedProperty)) return;
        list.SetValue(WatchedProperty, true);
        list.SelectionChanged += (_, e) =>
        {
            if (!ReferenceEquals(e.OriginalSource, list)) return;
            if (list.SelectedItem is IChoice c) list.SetCurrentValue(IdProperty, c.Id);
            else ShowSoon(list);
        };
        ((INotifyCollectionChanged)list.Items).CollectionChanged += (_, _) => ShowSoon(list);
    }

    /// <summary>Once the list has finished changing, and before it is drawn.</summary>
    static void ShowSoon(Selector list) => list.Dispatcher.BeginInvoke(DispatcherPriority.DataBind, () => Show(list));

    static void Show(Selector list)
    {
        var id = GetId(list);
        if (list.SelectedItem is IChoice now && now.Id == id) return;
        if (list.Items.OfType<IChoice>().FirstOrDefault(c => c.Id == id) is { } item) list.SelectedItem = item;
    }
}
