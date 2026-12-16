// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Content;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;

namespace Exponential.Windows.Pages;

/// <summary>
/// The tree picker (R2 in picker mode: E2 parent, E4 folder, E5 add location and move, A5 subtree) and the content
/// picker (tree + search: relation fields).
/// </summary>
public static class Pickers
{
    public sealed record Picked(int LocationId, int ContentId, string Name);

    /// <summary>Browse the tree and choose a location; null when cancelled.</summary>
    public static async Task<Picked?> PickLocationAsync(XamlRoot root, SiteContext site, int? start = null, bool contentMode = false)
    {
        var s = App.Services.S;
        var rootId = site.Capabilities.RootNodeId ?? site.Site.RootLocationId;
        var current = start ?? rootId;
        Picked? chosen = null;
        Picked? here = null;
        var list = new StackPanel { Spacing = 6 };
        var title = Ui.Text("", "headline");
        AutomationProperties.SetLiveSetting(title, AutomationLiveSetting.Polite);
        var search = new AutoSuggestBox { PlaceholderText = s["searchHint"], QueryIcon = new SymbolIcon(Symbol.Find), Visibility = contentMode ? Visibility.Visible : Visibility.Collapsed };
        AutomationProperties.SetName(search, s["searchHint"]);
        var up = Ui.IconButton("up", s["winUp"], () => { }, "PickerUp");
        var panel = new StackPanel { Spacing = 12, MinWidth = 480 };
        panel.Children.Add(search);
        panel.Children.Add(Ui.Row(8, up, title));
        panel.Children.Add(new ScrollViewer { Content = list, MaxHeight = 460 });
        var dialog = new ContentDialog
        {
            XamlRoot = root,
            Title = contentMode ? s["editorPickContent"] : s["editorPickParent"],
            Content = panel,
            PrimaryButtonText = contentMode ? s["actionOk"] : s["editorPickHere"],
            CloseButtonText = s["actionCancel"],
            DefaultButton = ContentDialogButton.Primary,
            IsPrimaryButtonEnabled = !contentMode,
        };

        async Task ShowAsync(int locationId)
        {
            current = locationId;
            list.Children.Clear();
            list.Children.Add(Ui.Loading());
            try
            {
                var loc = await site.Api.GetLocationAsync(locationId);
                here = new Picked(locationId, loc.Value.Id, loc.Value.Name);
                title.Text = loc.Value.Name;
                up.IsEnabled = locationId != rootId && loc.Value.Location?.ParentId is { } p && p > 1;
                up.Tag = loc.Value.Location?.ParentId;
                var children = await site.Api.ListChildrenAsync(locationId, 50, 0);
                list.Children.Clear();
                if (children.Value.Items.Count == 0) list.Children.Add(Ui.Text(s["emptyChildren"], "subhead"));
                foreach (var child in children.Value.Items)
                {
                    var c = child;
                    var row = new Grid { ColumnSpacing = 8 };
                    row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    var open = Ui.Card(Ui.Row(8, Ui.Icon("folder"), Ui.Text(c.Name, "body")), () => _ = ShowAsync(c.LocationId ?? 0), c.Name);
                    row.Children.Add(open);
                    if (contentMode)
                    {
                        var pick = Ui.IconButton("check", s["actionOk"] + ": " + c.Name, () =>
                        {
                            chosen = new Picked(c.LocationId ?? 0, c.Id, c.Name);
                            dialog.Hide();
                        });
                        Grid.SetColumn(pick, 1);
                        row.Children.Add(pick);
                    }
                    list.Children.Add(row);
                }
            }
            catch (Exception e)
            {
                list.Children.Clear();
                list.Children.Add(Ui.Error(e, () => _ = ShowAsync(locationId)));
            }
        }

        up.Click += (sender_, args_) => { if (up.Tag is int parent) _ = ShowAsync(parent); };
        search.QuerySubmitted += async (sender_, args) =>
        {
            if (args.QueryText.Trim().Length < 2) return;
            list.Children.Clear();
            try
            {
                var results = await site.Api.SearchAsync(args.QueryText.Trim(), null, 25, 0);
                title.Text = s.Get("winResults", ("count", results.Value.Total));
                foreach (var item in results.Value.Items)
                {
                    var c = item;
                    list.Children.Add(Ui.Card(Ui.Column(2, Ui.Text(c.Name, "bodyStrong"), Ui.Text(c.ClassName, "footnote")), () =>
                    {
                        chosen = new Picked(c.LocationId ?? c.MainLocationId ?? 0, c.Id, c.Name);
                        dialog.Hide();
                    }, c.Name));
                }
            }
            catch (Exception e) { list.Children.Add(Ui.Error(e)); }
        };
        _ = ShowAsync(current);
        var result = await dialog.ShowAsync();
        if (chosen is not null) return chosen;
        return result == ContentDialogResult.Primary ? here : null;
    }
}
