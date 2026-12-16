using System.ComponentModel;
using Fetchmark.Core;

namespace Fetchmark;

/// <summary>The app's text, for XAML: {Binding L[nav.download]}. Changing the language updates every binding.</summary>
public sealed class Loc(Dictionary<string, Dictionary<string, string>> table, string language) : INotifyPropertyChanged
{
    Strings strings = new(table, language);

    public event PropertyChangedEventHandler? PropertyChanged;

    public string Language => strings.Language;

    public string this[string key] => strings.T(key);

    public string T(string key, params (string Name, string Value)[] values) => strings.T(key, values);

    public void SetLanguage(string language)
    {
        strings = new Strings(table, language);
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs("Item[]"));
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Language)));
    }
}
