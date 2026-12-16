// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text.Json.Nodes;
using Exponential.Core.Content;
using Exponential.Core.Json;
using Exponential.Core.Net;
using Exponential.Core.Operations;
using Exponential.Core.RichText;
using Exponential.Core.Routing;
using Exponential.Core.Storage;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace Exponential.Windows.Pages;

/// <summary>
/// E1 My drafts: drafts on this device (created or opened here) with pending saves, merged with the server's drafts
/// of recently edited objects (set <c>editorial</c>; gap G3: no server-wide list). Discard per row.
/// </summary>
public sealed class DraftsPage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navDrafts"]);
        ClearCommands();
        AddCommand("create", S["navCreate"], () => Shell.Navigator.Navigate(new Route.NewContent(null, null)), "NewContent");
        AddRefreshCommand();
        Body.Children.Clear();
        await SendPendingAsync(site);
        var drafts = Services.Drafts.All(site.Site.Id);
        if (drafts.Count == 0) Body.Children.Add(Ui.Empty(S["emptyDrafts"], "drafts"));
        var busy = new HashSet<int>();
        var serverDrafts = new List<(int ContentId, int Version, string Name, string? Language)>();
        if (site.SetIsOn("editorial"))
        {
            // "another editor is working on it" and the server drafts of the objects edited here (gap G3)
            foreach (var id in drafts.Where(d => d.ContentId is not null).Select(d => d.ContentId!.Value).Distinct().Take(10))
            {
                try
                {
                    var editing = await site.Editorial.EditingAsync(id);
                    if (editing.Items().Any(e => !(e.Bool("mine") ?? false))) busy.Add(id);
                    foreach (var v in await site.Editorial.MyDraftsAsync(id))
                    {
                        if (v.Int("version") is not { } version || drafts.Any(d => d.ContentId == id && d.ServerVersion == version)) continue;
                        serverDrafts.Add((id, version, v.Str("name") ?? drafts.First(d => d.ContentId == id).Name,
                            v.Str("language") ?? v.Get("languages").Array().FirstOrDefault().Str()));
                    }
                }
                catch (Exception) { }
            }
        }
        foreach (var d in drafts) Body.Children.Add(Row(site, d, d.ContentId is { } cid && busy.Contains(cid)));
        foreach (var (id, version, name, lang) in serverDrafts)
        {
            Body.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("drafts"), Ui.Column(2, Ui.Text(name, "bodyStrong"),
                Ui.Text(S.Get("versionsNumber", ("number", version)) + (lang is null ? "" : " · " + lang), "footnote"))),
                () => Shell.Navigator.Navigate(new Route.Edit(id, version, lang)), name));
        }
    }

    /// <summary>Pending saves go out in order when online (spec section 8).</summary>
    async Task SendPendingAsync(SiteContext site)
    {
        foreach (var d in Services.Drafts.PendingSaves(site.Site.Id))
        {
            try
            {
                await EditPage.SaveToServerAsync(site, d, Services.Drafts, publish: false);
                d.PendingSave = false;
                Services.Drafts.Save(d);
            }
            catch (AppException e) when (e.Kind == AppErrorKind.Offline) { break; }
            catch (Exception) { }
        }
    }

    FrameworkElement Row(SiteContext site, LocalDraft d, bool busy)
    {
        var meta = new List<string> { d.ClassName };
        if (d.Language is { } l) meta.Add(l);
        meta.Add(Ui.When(d.Modified));
        var badges = Ui.Row(8);
        if (d.PendingSave) badges.Children.Add(Ui.Row(4, Ui.Icon("offline", 12, brush: "warning"), Ui.Text(S["editorPendingSave"], "footnote", "warning")));
        else if (d.LocalOnly) badges.Children.Add(Ui.Row(4, Ui.Icon("info", 12), Ui.Text(S["editorLocalOnly"], "footnote")));
        if (busy) badges.Children.Add(Ui.Row(4, Ui.Icon("lock", 12, brush: "warning"), Ui.Text(S["winOtherEditor"], "footnote", "warning")));
        var name = string.IsNullOrWhiteSpace(d.Name) ? S.Get("editorNewTitle", ("className", d.ClassName)) : d.Name;
        var card = Ui.Card(Ui.Row(12, Ui.Icon("drafts"), Ui.Column(2, Ui.Text(name, "bodyStrong"), Ui.Text(string.Join(" · ", meta), "footnote"), badges)),
            () => Shell.Navigator.Open(typeof(EditPage), d.Id), name);
        var grid = new Grid { ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.Children.Add(card);
        var discard = Ui.IconButton("discard", S["editorDiscard"] + ": " + name, async () =>
        {
            if (!await Ui.ConfirmAsync(XamlRoot, S["editorDiscard"], S["editorDiscardConfirm"], S["actionDelete"], destructive: true)) return;
            try
            {
                if (d.ContentId is { } id && d.ServerVersion is { } version) await EditPage.DiscardOnServerAsync(site, id, version);
                Services.Drafts.Remove(site.Site.Id, d.Id);
                Refresh();
            }
            catch (Exception e) { ToastError(e); }
        }, $"Discard{d.Id:N}");
        Grid.SetColumn(discard, 1);
        grid.Children.Add(discard);
        return grid;
    }
}

/// <summary>E2 Create: a parent (tree or recent parents), a class the user may create there, a language; then E3.</summary>
public sealed class CreatePage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navCreate"]);
        ClearCommands();
        var route = Parameter as Route.NewContent ?? new Route.NewContent(null, null);
        Body.Children.Clear();
        if (route.ParentLocationId is not { } parent)
        {
            Body.Children.Add(Ui.Heading(S["editorPickParent"], 2));
            Body.Children.Add(Ui.Button(S["mediaChooseFolder"], "folder", async () =>
            {
                if (await Pickers.PickLocationAsync(XamlRoot, site) is { } p) Choose(p.LocationId);
            }, accent: true, automationId: "PickParent"));
            var recent = Services.Settings.Value.RecentParents;
            if (recent.Count > 0)
            {
                Body.Children.Add(Ui.Text(S["winRecentParents"], "subhead"));
                foreach (var id in recent.Take(8))
                {
                    var name = site.Api.CachedLocation(id)?.Value.Name ?? $"#{id}";
                    Body.Children.Add(Ui.Card(Ui.Row(8, Ui.Icon("folder"), Ui.Text(name, "body")), () => Choose(id), name));
                }
            }
            return;
        }
        if (route.ClassIdentifier is not null)
        {
            Shell.Navigator.Open(typeof(EditPage), route);
            return;
        }
        var location = await site.Api.GetLocationAsync(parent, Cancellation);
        Body.Children.Add(Ui.Text(S["winParent"] + ": " + location.Value.Name, "subhead"));
        Body.Children.Add(Ui.Heading(S["editorPickClass"], 2));
        Body.Children.Add(Ui.Loading());
        IReadOnlyList<string>? allowed = null;
        if (site.SetIsOn("access"))
        {
            try { allowed = (await site.Reader.CapabilitiesAsync(new[] { parent })).FirstOrDefault()?.CreateClasses; }
            catch (Exception) { }
        }
        var classes = (await site.Api.ListClassesAsync(Cancellation)).Value;
        Body.Children.RemoveAt(Body.Children.Count - 1);
        var list = classes.Where(c => allowed is null || allowed.Contains(c.Identifier)).OrderBy(c => c.Name, StringComparer.CurrentCulture).ToList();
        if (list.Count == 0) Body.Children.Add(Ui.Empty(S["errorForbidden"], "lock"));
        var languages = site.Capabilities.Languages;
        ComboBox? language = null;
        if (languages.Count > 1)
        {
            language = new ComboBox { Header = S["editorLanguage"], ItemsSource = languages.ToList(), SelectedIndex = 0, MinWidth = 200 };
            Body.Children.Add(language);
        }
        var wrap = new WrapPanel { Spacing = 8 };
        foreach (var c in list)
        {
            var cls = c;
            var card = Ui.Card(Ui.Column(2, Ui.Text(cls.Name, "bodyStrong"), Ui.Text(cls.Identifier, "footnote")), () =>
            {
                var lang = language?.SelectedItem as string ?? languages.FirstOrDefault();
                var draft = LocalDraft.New(site.Site.Id, parent, cls.Identifier, cls.Name, lang);
                foreach (var f in cls.Fields.Where(f => !FieldInterpreter.HiddenDatatypes.Contains(f.Datatype)))
                    draft.Values[f.Identifier] = EditorValue.Empty(f.Datatype);
                Services.Drafts.Save(draft);
                Shell.Navigator.Open(typeof(EditPage), draft.Id);
            }, cls.Name);
            ((FrameworkElement)card).Width = 240;
            AutomationProperties.SetAutomationId(card, "Class_" + cls.Identifier);
            wrap.Children.Add(card);
        }
        Body.Children.Add(wrap);
    }

    void Choose(int locationId)
    {
        Services.Settings.Update(x =>
        {
            x.RecentParents.Remove(locationId);
            x.RecentParents.Insert(0, locationId);
            if (x.RecentParents.Count > 10) x.RecentParents.RemoveRange(10, x.RecentParents.Count - 10);
        });
        Shell.Navigator.Navigate(new Route.NewContent(locationId, null));
    }
}

/// <summary>
/// E3 Edit: the form of the class contract with the field editors of spec 9, live preview beside it on wide windows,
/// Save draft (Ctrl+S), Preview, Publish (Ctrl+Enter) with the conflict dialog, Discard; autosave every 5 s, edit
/// lock with set <c>editorial</c>.
/// </summary>
public sealed class EditPage : ExpPage
{
    LocalDraft? _draft;
    ContentClassInfo? _class;
    readonly Dictionary<string, TextBlock> _errors = new();
    readonly DispatcherTimer _autosave = new() { Interval = TimeSpan.FromSeconds(5) };
    readonly StackPanel _preview = new() { Spacing = 12, Padding = new Thickness(24, 8, 24, 32) };
    bool _dirty;
    bool _locked;
    bool _busy;

    protected override bool ScrollsBody => false;

    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        ClearCommands();
        Body.Children.Clear();
        PaneHost.Children.Clear();
        PaneHost.Children.Add(Ui.Loading());
        _draft = await OpenDraftAsync(site);
        SetTitle(string.IsNullOrWhiteSpace(_draft.Name) ? S.Get("editorNewTitle", ("className", _draft.ClassName)) : _draft.Name);
        _class = (await site.Api.GetClassAsync(_draft.ClassIdentifier, Cancellation)).Value;
        foreach (var f in _class.Fields.Where(f => !FieldInterpreter.HiddenDatatypes.Contains(f.Datatype) && !_draft.Values.ContainsKey(f.Identifier)))
            _draft.Values[f.Identifier] = EditorValue.Empty(f.Datatype);
        await AcquireLockAsync(site);
        BuildCommands(site);
        BuildForm(site);
        _autosave.Tick += (_, _) => Autosave();
        _autosave.Start();
    }

    protected override void OnLeave()
    {
        _autosave.Stop();
        Autosave();
        if (Site is { } site && _draft?.ContentId is { } id && site.SetIsOn("editorial") && !_locked)
            _ = site.Editorial.ReleaseLockAsync(id, _draft.Language).ContinueWith(_ => { }, TaskScheduler.Default);
    }

    async Task<LocalDraft> OpenDraftAsync(SiteContext site)
    {
        switch (Parameter)
        {
            case Guid id:
                return Services.Drafts.Get(site.Site.Id, id) ?? throw new AppException(AppErrorKind.NotFound);
            case Route.NewContent { ParentLocationId: { } parent, ClassIdentifier: { } cls }:
            {
                var c = (await site.Api.GetClassAsync(cls, Cancellation)).Value;
                var d = LocalDraft.New(site.Site.Id, parent, c.Identifier, c.Name, site.Capabilities.Languages.FirstOrDefault());
                Services.Drafts.Save(d);
                return d;
            }
            case Route.Edit e:
            {
                if (Services.Drafts.FindByContent(site.Site.Id, e.ContentId, e.Language) is { } existing && (e.Version is null || existing.ServerVersion == e.Version))
                    return existing;
                var content = (await site.Api.GetContentAsync(e.ContentId, Cancellation)).Value;
                var c = (await site.Api.GetClassAsync(content.ClassIdentifier, Cancellation)).Value;
                var d = LocalDraft.New(site.Site.Id, content.LocationId, content.ClassIdentifier, content.ClassName, e.Language ?? content.Language);
                d.ContentId = content.Id;
                d.Name = content.Name;
                d.HasUnsentChanges = false;
                try { d.BaseVersion = (await site.Writer.ReadVersionAsync(content.Id, null, e.Language)).Int("currentVersion"); }
                catch (AppException) { } // expectedVersion is then not sent
                if (e.Version is { } version)
                {
                    // an existing server draft: its values through GraphQL
                    d.ServerVersion = version;
                    var node = await site.Writer.ReadVersionAsync(content.Id, version, e.Language);
                    foreach (var f in node.Get("formFields").Array())
                        if (f.Str("identifier") is { } fid && f.Str("datatype") is { } dt) d.Values[fid] = EditorValue.From(f.Get("value"), dt);
                }
                else
                {
                    foreach (var f in c.Fields.Where(f => !FieldInterpreter.HiddenDatatypes.Contains(f.Datatype)))
                        d.Values[f.Identifier] = EditorValue.From(content.Fields[f.Identifier], f.Datatype);
                }
                Services.Drafts.Save(d);
                return d;
            }
            default:
                throw new AppException(AppErrorKind.NotFound);
        }
    }

    async Task AcquireLockAsync(SiteContext site)
    {
        if (!site.SetIsOn("editorial") || _draft?.ContentId is not { } id) return;
        try
        {
            await site.Editorial.AcquireLockAsync(id, _draft.Language);
        }
        catch (AppException e) when (e.Kind == AppErrorKind.Conflict)
        {
            _locked = true;
            string? holder = null;
            try { holder = EditorialService.LockHolder(await site.Editorial.LockAsync(id, _draft.Language)); } catch (Exception) { }
            Body.Children.Add(Ui.Banner(S.Get("editorLocked", ("name", holder ?? "?")), InfoBarSeverity.Warning));
        }
        catch (Exception) { }
    }

    void BuildCommands(SiteContext site)
    {
        var save = Ui.BarButton("save", S["editorSaveDraft"], () => _ = SaveAsync(site, publish: false), "SaveDraft");
        save.KeyboardAccelerators.Add(new KeyboardAccelerator { Key = VirtualKey.S, Modifiers = VirtualKeyModifiers.Control });
        var publish = Ui.BarButton("publish", S["editorPublish"], () => _ = SaveAsync(site, publish: true), "Publish");
        publish.KeyboardAccelerators.Add(new KeyboardAccelerator { Key = VirtualKey.Enter, Modifiers = VirtualKeyModifiers.Control });
        var preview = Ui.BarButton("preview", S["editorPreview"], () => _ = PreviewAsync(site), "Preview");
        save.IsEnabled = publish.IsEnabled = !_locked;
        Commands.PrimaryCommands.Add(save);
        Commands.PrimaryCommands.Add(preview);
        Commands.PrimaryCommands.Add(publish);
        AddCommand("discard", S["editorDiscard"], () => _ = DiscardAsync(site), "Discard", overflow: true);
        if (_draft?.ContentId is { } id)
        {
            if (site.SetIsOn("editorial")) AddCommand("versions", S["actionVersions"], () => Shell.Navigator.Navigate(new Route.Versions(id)), overflow: true);
            AddCommand("location", S["actionLocations"], () => Shell.Navigator.Navigate(new Route.Locations(id)), overflow: true);
            AddCommand("translate", S["actionTranslations"], () => Shell.Navigator.Navigate(new Route.Translations(id)), overflow: true);
        }
    }

    void BuildForm(SiteContext site)
    {
        var draft = _draft!;
        PaneHost.Children.Clear();
        PaneHost.ColumnDefinitions.Clear();
        var wide = (App.Current?.Window?.Frame.ActualWidth ?? 0) >= 1024;
        var form = new StackPanel { Spacing = 20, Padding = new Thickness(24, 8, 24, 48), MaxWidth = 760, HorizontalAlignment = wide ? HorizontalAlignment.Stretch : HorizontalAlignment.Center };
        var meta = new List<string> { draft.ClassName };
        if (draft.Language is { } l) meta.Add(l);
        if (draft.ServerVersion is { } v) meta.Add(S.Get("versionsNumber", ("number", v)));
        form.Children.Add(Ui.Text(string.Join(" · ", meta), "subhead"));
        var ctx = new FieldEditors.Context(site, XamlRoot, Shell, draft.Language, () => { _dirty = true; draft.HasUnsentChanges = true; UpdatePreview(site); }, draft.ContentId);
        _errors.Clear();
        foreach (var field in _class!.Fields.Where(f => !FieldInterpreter.HiddenDatatypes.Contains(f.Datatype)))
        {
            if (!draft.Values.TryGetValue(field.Identifier, out var value)) continue;
            var (element, error) = FieldEditors.Build(field, value, ctx);
            if (_locked) element.IsHitTestVisible = false;
            _errors[field.Identifier] = error;
            form.Children.Add(element);
        }
        var formScroll = new ScrollViewer { Content = form };
        AutomationProperties.SetName(formScroll, S["winForm"]);
        PaneHost.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        PaneHost.Children.Add(formScroll);
        if (wide)
        {
            PaneHost.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            var previewScroll = new ScrollViewer { Content = _preview, Background = Ui.Brush("surface") };
            AutomationProperties.SetName(previewScroll, S["editorPreview"]);
            Grid.SetColumn(previewScroll, 1);
            PaneHost.Children.Add(previewScroll);
            UpdatePreview(site);
        }
    }

    /// <summary>The live preview: the form's values through R3's renderers.</summary>
    void UpdatePreview(SiteContext site)
    {
        if (_draft is null || _class is null) return;
        _preview.Children.Clear();
        _preview.Children.Add(Ui.Text(S["editorPreview"], "footnote"));
        var title = _class.Fields.Where(f => f.Datatype == "ezstring").Select(f => _draft.Values.GetValueOrDefault(f.Identifier)?.Text).FirstOrDefault(t => !string.IsNullOrWhiteSpace(t));
        _preview.Children.Add(Ui.Heading(title ?? _draft.ClassName, 2));
        foreach (var f in _class.Fields)
        {
            if (!_draft.Values.TryGetValue(f.Identifier, out var v) || v.IsEmpty) continue;
            switch (v.Kind)
            {
                case "richText":
                    _preview.Children.Add(RichTextView.Render(RichTextMarkup.ToHtml(v.Text ?? ""), site, _ => { }));
                    break;
                case "text":
                    if (v.Text != title) _preview.Children.Add(Ui.Text(v.Text ?? "", "reading"));
                    break;
                case "file" when v.Upload is { } up && up.MimeType.StartsWith("image/"):
                    var img = new Image { MaxHeight = 320, HorizontalAlignment = HorizontalAlignment.Left };
                    if (!string.IsNullOrEmpty(v.Text)) AutomationProperties.SetName(img, v.Text);
                    ImageLoader.LoadFile(img, up.LocalPath);
                    _preview.Children.Add(img);
                    break;
                default:
                    if (v.ToFieldInput(f.Identifier) is { Value.Length: > 0 } input && v.Kind is not ("file" or "unsupported"))
                        _preview.Children.Add(Ui.Pair(f.Name, input.Value));
                    break;
            }
        }
    }

    void Autosave()
    {
        if (!_dirty || _draft is null) return;
        _dirty = false;
        _draft.Name = NameOf(_draft, _class) ?? _draft.Name;
        Services.Drafts.Save(_draft);
    }

    static string? NameOf(LocalDraft d, ContentClassInfo? cls)
        => cls?.Fields.Where(f => f.Datatype is "ezstring").Select(f => d.Values.GetValueOrDefault(f.Identifier)?.Text).FirstOrDefault(t => !string.IsNullOrWhiteSpace(t));

    bool Validate()
    {
        foreach (var e in _errors.Values) { e.Text = ""; e.Visibility = Visibility.Collapsed; }
        var ok = true;
        var requireAlt = Services.Config.Features.RequireAltText;
        foreach (var f in _class!.Fields)
        {
            if (!_draft!.Values.TryGetValue(f.Identifier, out var v) || !_errors.TryGetValue(f.Identifier, out var error)) continue;
            string? message = null;
            if (f.Required && v.IsEmpty && v.Kind != "unsupported") message = S.Get("editorFieldRequired", ("field", f.Name));
            else if (f.Datatype == "ezimage" && v.Upload is not null && requireAlt && string.IsNullOrWhiteSpace(v.Text)) message = S["editorAltRequired"];
            if (message is null) continue;
            error.Text = message;
            error.Visibility = Visibility.Visible;
            ok = false;
        }
        return ok;
    }

    /// <summary>Save draft or publish (spec E3); offline a save waits as a pending save, a publish never does.</summary>
    async Task SaveAsync(SiteContext site, bool publish)
    {
        if (_busy || _draft is null || _locked) return;
        if (!Validate()) { Toast(S["errorBadInput"], InfoBarSeverity.Warning); return; }
        _busy = true;
        Autosave();
        try
        {
            var result = await SaveToServerAsync(site, _draft, Services.Drafts, publish);
            _draft.PendingSave = false;
            Services.Drafts.Save(_draft);
            if (!publish) { Toast(S["editorSaved"]); BuildCommandsAgain(site); return; }
            await AfterPublishAsync(site, result);
        }
        catch (AppException e) when (e.Kind == AppErrorKind.Offline && !publish)
        {
            _draft.PendingSave = true;
            Services.Drafts.Save(_draft);
            Toast(S["editorSavedOffline"], InfoBarSeverity.Warning);
        }
        catch (AppException e) when (e.Kind == AppErrorKind.Conflict && publish)
        {
            await ConflictAsync(site);
        }
        catch (AppException e) when (e.Kind == AppErrorKind.BadInput && e.Field is { } field && _errors.TryGetValue(field, out var error))
        {
            error.Text = e.Detail ?? S["errorBadInput"];
            error.Visibility = Visibility.Visible;
            Toast(S["errorBadInput"], InfoBarSeverity.Error);
        }
        catch (Exception e)
        {
            ToastError(e);
        }
        finally
        {
            _busy = false;
        }
    }

    void BuildCommandsAgain(SiteContext site)
    {
        ClearCommands();
        BuildCommands(site);
    }

    /// <summary>The write of a save or publish. Content is created on the first save (spec E2), a translation with
    /// translateContent (E6); with DraftEditing off (gap G4) one server draft per editing session.</summary>
    public static async Task<WriteResult> SaveToServerAsync(SiteContext site, LocalDraft draft, DraftStore store, bool publish)
    {
        var order = new List<string>(draft.Values.Keys);
        try
        {
            var cls = await site.Api.GetClassAsync(draft.ClassIdentifier);
            order = cls.Value.Fields.Select(f => f.Identifier).Where(draft.Values.ContainsKey).ToList();
        }
        catch (AppException e) when (e.Kind != AppErrorKind.Offline) { }

        WriteResult result;
        if (draft.ContentId is null)
        {
            result = await site.Writer.CreateAsync(draft, order, publish);
            draft.ContentId = result.ContentId;
            draft.ServerVersion = publish ? null : result.Version;
        }
        else if (draft.IsTranslation && draft.ServerVersion is null)
        {
            result = await site.Writer.TranslateAsync(draft, order, publish);
            draft.ServerVersion = publish ? null : result.Version;
        }
        else if (draft.ServerVersion is { } version)
        {
            if (draft.HasUnsentChanges)
            {
                try
                {
                    result = await site.Writer.UpdateDraftAsync(draft, order);
                }
                catch (AppException e) when (e.Kind is AppErrorKind.Disabled or AppErrorKind.NotSupported)
                {
                    // DraftEditing off (G4): a new version with the current values
                    result = await site.Writer.UpdateAsync(draft, order, publish);
                    draft.ServerVersion = publish ? null : result.Version;
                    draft.HasUnsentChanges = false;
                    store.Save(draft);
                    return result;
                }
            }
            else
            {
                result = new WriteResult("DRAFT", draft.ContentId, null, version);
            }
            if (publish) result = await site.Writer.PublishDraftAsync(draft.ContentId!.Value, version, draft.BaseVersion);
        }
        else
        {
            result = await site.Writer.UpdateAsync(draft, order, publish);
            draft.ServerVersion = publish ? null : result.Version;
        }
        draft.HasUnsentChanges = false;
        store.Save(draft);
        return result;
    }

    async Task AfterPublishAsync(SiteContext site, WriteResult result)
    {
        var draft = _draft!;
        switch (result.Status)
        {
            case "PUBLISHED":
                Services.Drafts.Remove(site.Site.Id, draft.Id);
                Toast(S["editorPublished"]);
                Shell.Navigator.Navigate(result.NodeId is { } node ? new Route.Location(node) : new Route.Content(result.ContentId ?? draft.ContentId ?? 0));
                break;
            case "PENDING":
                Services.Drafts.Remove(site.Site.Id, draft.Id);
                Toast(S["editorPending"], InfoBarSeverity.Informational);
                Shell.Navigator.Navigate(new Route.Drafts());
                break;
            case "CANCELLED":
                Toast(S["editorCancelled"], InfoBarSeverity.Warning);
                break;
            default:
                Toast(S["editorSaved"]);
                break;
        }
        await Task.CompletedTask;
    }

    /// <summary>"Someone published a newer version. Reload / Publish anyway" (spec E3).</summary>
    async Task ConflictAsync(SiteContext site)
    {
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = S["editorConflictTitle"],
            Content = Ui.Text(S["editorConflictBody"]),
            PrimaryButtonText = S["editorConflictPublishAnyway"],
            SecondaryButtonText = S["editorConflictReload"],
            CloseButtonText = S["actionCancel"],
            DefaultButton = ContentDialogButton.Close,
        };
        var answer = await dialog.ShowAsync();
        if (answer == ContentDialogResult.Primary && _draft?.ContentId is { } id && _draft.ServerVersion is { } version)
        {
            try { await AfterPublishAsync(site, await site.Writer.PublishDraftAsync(id, version, null)); }
            catch (Exception e) { ToastError(e); }
        }
        else if (answer == ContentDialogResult.Secondary && _draft?.ContentId is { } cid)
        {
            Services.Drafts.Remove(site.Site.Id, _draft.Id);
            Shell.Navigator.Navigate(new Route.Edit(cid, null, _draft.Language));
        }
    }

    async Task PreviewAsync(SiteContext site)
    {
        if (_draft is null) return;
        try
        {
            if (_draft.ServerVersion is null || _draft.HasUnsentChanges)
            {
                if (!Validate()) return;
                await SaveToServerAsync(site, _draft, Services.Drafts, publish: false);
            }
            await site.Writer.CreatePreviewTokenAsync(_draft.ContentId!.Value, _draft.ServerVersion, _draft.Language);
            UpdatePreview(site);
            if (_preview.Parent is ScrollViewer old) old.Content = null;
            var panel = new ScrollViewer { MaxHeight = 640 };
            panel.Content = _preview;
            var dialog = new ContentDialog { XamlRoot = XamlRoot, Title = S["editorPreview"], Content = panel, CloseButtonText = S["actionClose"] };
            await dialog.ShowAsync();
            panel.Content = null;
            BuildForm(site);
        }
        catch (Exception e)
        {
            ToastError(e);
        }
    }

    async Task DiscardAsync(SiteContext site)
    {
        if (_draft is null) return;
        if (!await Ui.ConfirmAsync(XamlRoot, S["editorDiscard"], S["editorDiscardConfirm"], S["actionDelete"], destructive: true)) return;
        try
        {
            if (_draft.ContentId is { } id && _draft.ServerVersion is { } version) await DiscardOnServerAsync(site, id, version);
            Services.Drafts.Remove(site.Site.Id, _draft.Id);
            _dirty = false;
            _draft = null;
            Shell.Navigator.Navigate(new Route.Drafts());
        }
        catch (Exception e)
        {
            ToastError(e);
        }
    }

    /// <summary>discardDraft needs DraftEditing; otherwise editorial.drafts.discard.</summary>
    public static async Task DiscardOnServerAsync(SiteContext site, int contentId, int version)
    {
        try { await site.Writer.DiscardDraftAsync(contentId, version); }
        catch (AppException e) when (e.Kind is AppErrorKind.Disabled && site.SetIsOn("editorial"))
        {
            await site.Editorial.DiscardAsync(contentId, version);
        }
    }
}

/// <summary>E4 Media: several images from files, alt text (required unless decorative), name, target folder,
/// progress per file, failed uploads stay to retry (spec E4).</summary>
public sealed class MediaPage : ExpPage
{
    sealed class Item
    {
        public required string Path { get; init; }
        public required string FileName { get; init; }
        public string Name { get; set; } = "";
        public string Alt { get; set; } = "";
        public bool Decorative { get; set; }
        public string State { get; set; } = "";
        public int Failures { get; set; }
    }

    readonly List<Item> _items = new();
    readonly StackPanel _list = new() { Spacing = 12 };
    int? _folder;
    string _folderName = "";

    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["mediaTitle"]);
        ClearCommands();
        AddCommand("image", S["editorPickImage"], () => _ = PickAsync(), "PickImages");
        AddCommand("upload", S["mediaUpload"], () => _ = UploadAllAsync(site), "UploadAll");
        _folder ??= Services.Settings.Value.LastMediaFolder.TryGetValue(site.Site.Id, out var last) ? last : Services.Config.Media.DefaultParentLocationId;
        if (_folder is { } f)
        {
            try { _folderName = (await site.Api.GetLocationAsync(f, Cancellation)).Value.Name; } catch (AppException) { _folderName = $"#{f}"; }
        }
        Render(site);
    }

    void Render(SiteContext site)
    {
        Body.Children.Clear();
        Body.Children.Add(Ui.Row(12, Ui.Text(S["mediaFolder"] + ": " + (_folder is null ? "–" : _folderName), "bodyStrong"),
            Ui.Button(S["mediaChooseFolder"], "folder", async () =>
            {
                if (await Pickers.PickLocationAsync(XamlRoot, site, _folder) is { } p)
                {
                    _folder = p.LocationId;
                    _folderName = p.Name;
                    Services.Settings.Update(x => x.LastMediaFolder[site.Site.Id] = p.LocationId);
                    Render(site);
                }
            }, automationId: "ChooseFolder")));
        Body.Children.Add(_list);
        RenderItems(site);
    }

    void RenderItems(SiteContext site)
    {
        _list.Children.Clear();
        if (_items.Count == 0) { _list.Children.Add(Ui.Empty(S["winNoImagesPicked"], "media")); return; }
        foreach (var item in _items)
        {
            var it = item;
            var preview = new Image { Width = 120, Height = 90, Stretch = Microsoft.UI.Xaml.Media.Stretch.UniformToFill };
            AutomationProperties.SetAccessibilityView(preview, AccessibilityView.Raw);
            ImageLoader.LoadFile(preview, it.Path);
            var name = new TextBox { Header = S["mediaName"], Text = it.Name };
            name.TextChanged += (_, _) => it.Name = name.Text;
            var alt = new TextBox { Header = S["editorAltText"], Text = it.Alt, IsEnabled = !it.Decorative };
            alt.TextChanged += (_, _) => it.Alt = alt.Text;
            var deco = new CheckBox { Content = S["editorDecorative"], IsChecked = it.Decorative };
            deco.Checked += (_, _) => { it.Decorative = true; alt.IsEnabled = false; };
            deco.Unchecked += (_, _) => { it.Decorative = false; alt.IsEnabled = true; };
            var state = Ui.Text(it.State, "footnote", it.State == S["mediaFailed"] ? "danger" : null);
            AutomationProperties.SetLiveSetting(state, AutomationLiveSetting.Polite);
            var fields = Ui.Column(8, Ui.Text(it.FileName, "bodyStrong"), name, alt, deco, state);
            var remove = Ui.IconButton("close", S["actionRemove"] + ": " + it.FileName, () => { _items.Remove(it); RenderItems(site); });
            var row = new Grid { ColumnSpacing = 16 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.Children.Add(preview);
            Grid.SetColumn(fields, 1);
            row.Children.Add(fields);
            Grid.SetColumn(remove, 2);
            row.Children.Add(remove);
            _list.Children.Add(Ui.Card(row));
        }
    }

    async Task PickAsync()
    {
        var files = await Platform.PickFilesAsync(Shell, true, Platform.ImageExtensions);
        var dir = Path.Combine(Platform.DataDirectory, "uploads");
        Directory.CreateDirectory(dir);
        foreach (var file in files)
        {
            var local = Path.Combine(dir, Guid.NewGuid().ToString("N") + Path.GetExtension(file.Name));
            await using (var src = await file.OpenStreamForReadAsync())
            await using (var dst = File.Create(local))
                await src.CopyToAsync(dst);
            _items.Add(new Item { Path = local, FileName = file.Name, Name = Path.GetFileNameWithoutExtension(file.Name) });
        }
        if (Site is { } site) RenderItems(site);
    }

    async Task UploadAllAsync(SiteContext site)
    {
        if (_folder is not { } folder) { Toast(S["mediaChooseFolder"], InfoBarSeverity.Warning); return; }
        var requireAlt = Services.Config.Features.RequireAltText;
        if (_items.Any(i => requireAlt && !i.Decorative && string.IsNullOrWhiteSpace(i.Alt) && i.State != S["mediaUploaded"]))
        {
            Toast(S["editorAltRequired"], InfoBarSeverity.Warning);
            return;
        }
        foreach (var item in _items.Where(i => i.State != S["mediaUploaded"]).ToList())
        {
            item.State = S["winUploading"];
            RenderItems(site);
            Ui.Announce(_list, item.FileName + ": " + item.State);
            while (true)
            {
                try
                {
                    var data = await File.ReadAllBytesAsync(item.Path);
                    await site.Writer.UploadImageAsync(data, item.FileName, Platform.MimeType(item.FileName), folder, item.Name, item.Decorative ? "" : item.Alt,
                        site.Capabilities.Languages.FirstOrDefault());
                    item.State = S["mediaUploaded"];
                    break;
                }
                catch (AppException e) when (e.Kind == AppErrorKind.Offline && UploadBackoff.Next(++item.Failures) is { } wait)
                {
                    // the retry queue (spec 8): 5 s, 30 s, 2 min, 10 min, then manual
                    item.State = S.Get("winRetryIn", ("seconds", (int)wait.TotalSeconds));
                    RenderItems(site);
                    await Task.Delay(wait);
                }
                catch (Exception e)
                {
                    item.State = S["mediaFailed"] + ": " + Ui.Message(e);
                    break;
                }
            }
            RenderItems(site);
            Ui.Announce(_list, item.FileName + ": " + item.State);
        }
        if (_items.All(i => i.State == S["mediaUploaded"])) Toast(S["mediaUploaded"]);
    }
}

/// <summary>E5 Locations: the object's locations with path, main marker and hidden state; add, move, hide/reveal,
/// trash (spec E5), each shown only when the user may.</summary>
public sealed class LocationsPage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        var contentId = Parameter is Route.Locations r ? r.ContentId : 0;
        SetTitle(S["actionLocations"]);
        ClearCommands();
        AddRefreshCommand();
        ShowLoading();
        var node = await site.Writer.ReadVersionAsync(contentId, null, null);
        var main = node.Path("mainLocation", "id").Int();
        var locations = node.Get("locations").Array();
        var caps = new Dictionary<int, NodeCapabilities>();
        if (site.SetIsOn("access"))
        {
            try { foreach (var c in await site.Reader.CapabilitiesAsync(locations.Select(l => l.Int("id") ?? 0))) caps[c.NodeId] = c; }
            catch (Exception) { }
        }
        NodeCapabilities Cap(int nodeId) => caps.TryGetValue(nodeId, out var c) ? c : NodeCapabilities.Unknown(nodeId);
        Body.Children.Clear();
        Body.Children.Add(Ui.Text(node.Str("name") ?? "", "headline"));
        if (main is { } m && Cap(m).AddLocation)
            AddCommand("create", S["locationsAdd"], async () =>
            {
                if (await Pickers.PickLocationAsync(XamlRoot, site) is not { } p) return;
                await Run(site, () => site.Writer.AddLocationAsync(contentId, p.LocationId));
            }, "AddLocation");
        foreach (var l in locations)
        {
            if (l.Int("id") is not { } nodeId) continue;
            var hidden = (l.Bool("hidden") ?? false) || (l.Bool("invisible") ?? false);
            var title = "/" + (l.Str("urlAlias") ?? l.Str("pathString") ?? "").Trim('/');
            var info = Ui.Column(2, Ui.Text(title, "bodyStrong"), Ui.Text((nodeId == main ? S["locationsMain"] + " · " : "") + (hidden ? S["contentHidden"] : "") + $" #{nodeId}", "footnote"));
            var actions = Ui.Row(4);
            var cap = Cap(nodeId);
            if (cap.Move)
                actions.Children.Add(Ui.Button(S["locationsMove"], "move", async () =>
                {
                    if (await Pickers.PickLocationAsync(XamlRoot, site) is { } p) await Run(site, () => site.Writer.MoveAsync(nodeId, p.LocationId));
                }));
            if (cap.Hide)
                actions.Children.Add(hidden
                    ? Ui.Button(S["locationsReveal"], "preview", async () => await Run(site, () => site.Writer.RevealAsync(nodeId)))
                    : Ui.Button(S["locationsHide"], "hide", async () => await Run(site, () => site.Writer.HideAsync(nodeId))));
            if (cap.Remove)
                actions.Children.Add(Ui.Button(S["locationsTrash"], "discard", async () =>
                {
                    if (await Ui.ConfirmAsync(XamlRoot, S["locationsTrash"], S["locationsTrashConfirm"], S["locationsTrash"], destructive: true))
                        await Run(site, () => site.Writer.TrashAsync(nodeId));
                }));
            Body.Children.Add(Ui.Card(Ui.Column(8, info, actions)));
        }
    }

    async Task Run(SiteContext site, Func<Task<WriteResult>> action)
    {
        try
        {
            await action();
            site.Cache.RemoveAll(keepPinned: true);
            Toast(S["winDone"]);
            Refresh();
        }
        catch (Exception e) { ToastError(e); }
    }
}

/// <summary>E6 Translations: the object's languages against the installation's; translate opens E3 prefilled from
/// the main language (spec E6). Removing a translation is gap G5.</summary>
public sealed class TranslationsPage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        var contentId = Parameter is Route.Translations r ? r.ContentId : 0;
        SetTitle(S["actionTranslations"]);
        ClearCommands();
        ShowLoading();
        var content = (await site.Api.GetContentAsync(contentId, Cancellation)).Value;
        var all = site.Capabilities.Translations;
        Body.Children.Clear();
        Body.Children.Add(Ui.Text(content.Name, "headline"));
        foreach (var lang in content.Languages)
        {
            var name = all.FirstOrDefault(t => t.Code == lang).Name ?? lang;
            Body.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("success", brush: "success"), Ui.Text(name + (lang == content.MainLanguage ? " · " + S["locationsMain"] : ""), "body"),
                Ui.Button(S["actionEdit"], "edit", () => Shell.Navigator.Navigate(new Route.Edit(content.Id, null, lang))))));
        }
        var missing = all.Where(t => !content.Languages.Contains(t.Code)).ToList();
        if (missing.Count == 0) return;
        Body.Children.Add(Ui.Heading(S["translationsInto"], 2));
        foreach (var t in missing)
        {
            var target = t;
            Body.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("translate"), Ui.Text(target.Name, "body"), Ui.Button(S["translationsTranslate"], "translate", async () =>
            {
                try
                {
                    // prefilled from the main language (spec E6)
                    var cls = (await site.Api.GetClassAsync(content.ClassIdentifier)).Value;
                    var d = LocalDraft.New(site.Site.Id, content.LocationId, content.ClassIdentifier, content.ClassName, target.Code);
                    d.ContentId = content.Id;
                    d.IsTranslation = true;
                    d.Name = content.Name;
                    foreach (var f in cls.Fields.Where(f => !FieldInterpreter.HiddenDatatypes.Contains(f.Datatype)))
                        d.Values[f.Identifier] = EditorValue.From(content.Fields[f.Identifier], f.Datatype);
                    Services.Drafts.Save(d);
                    Shell.Navigator.Open(typeof(EditPage), d.Id);
                }
                catch (Exception e) { ToastError(e); }
            }))));
        }
    }
}

/// <summary>E7 Versions (set <c>editorial</c>): list with status, creator, date, languages; two selected: field diff;
/// open a draft in E3, discard it; restore an archived version as a new draft.</summary>
public sealed class VersionsPage : ExpPage
{
    readonly List<int> _selected = new();

    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        var contentId = Parameter is Route.Versions v ? v.ContentId : 0;
        SetTitle(S["versionsTitle"]);
        ClearCommands();
        if (!site.SetIsOn("editorial")) { Body.Children.Clear(); Body.Children.Add(Ui.FeatureOff("editorial")); return; }
        AddCommand("diff", S["versionsCompare"], () => _ = CompareAsync(site, contentId), "Compare");
        AddRefreshCommand();
        ShowLoading();
        var versions = await site.Editorial.VersionsAsync(contentId);
        Body.Children.Clear();
        Body.Children.Add(Ui.Text(S["versionsSelectTwo"], "subhead"));
        foreach (var ver in versions)
        {
            if (ver.Int("version") is not { } number) continue;
            var status = (ver.Str("status") ?? "").ToLowerInvariant();
            var statusText = status switch
            {
                "draft" => S["statusDraft"], "published" => S["statusPublished"], "pending" => S["statusPending"],
                "archived" => S["statusArchived"], "rejected" => S["statusRejected"], _ => status,
            };
            var langs = string.Join(", ", ver.Get("languages").Array().Select(l => l.Str() ?? l.Str("code")).OfType<string>());
            var creator = ver.Str("creatorName") ?? ver.Path("creator", "name").Str() ?? "";
            var when = ContentItem.ParseDate(ver.Str("modified") ?? ver.Str("created"));
            var check = new CheckBox { Content = S.Get("versionsNumber", ("number", number)), IsChecked = _selected.Contains(number) };
            check.Checked += (_, _) => { _selected.Add(number); while (_selected.Count > 2) _selected.RemoveAt(0); };
            check.Unchecked += (_, _) => _selected.Remove(number);
            var actions = Ui.Row(4);
            if (status == "draft")
            {
                actions.Children.Add(Ui.Button(S["actionEdit"], "edit", () => Shell.Navigator.Navigate(new Route.Edit(contentId, number, langs.Split(", ").FirstOrDefault()))));
                actions.Children.Add(Ui.Button(S["editorDiscard"], "discard", async () =>
                {
                    if (!await Ui.ConfirmAsync(XamlRoot, S["editorDiscard"], S["editorDiscardConfirm"], S["actionDelete"], true)) return;
                    try { await site.Editorial.DiscardAsync(contentId, number); Refresh(); } catch (Exception e) { ToastError(e); }
                }));
            }
            else if (status == "archived")
            {
                actions.Children.Add(Ui.Button(S["versionsRestore"], "restore", async () =>
                {
                    try
                    {
                        var created = await site.Editorial.CreateDraftAsync(contentId, number, null);
                        var newVersion = created.Int("version") ?? created.Path("version", "version").Int();
                        Toast(S["editorSaved"]);
                        if (newVersion is { } nv) Shell.Navigator.Navigate(new Route.Edit(contentId, nv, null));
                        else Refresh();
                    }
                    catch (Exception e) { ToastError(e); }
                }));
            }
            var row = Ui.Column(4, check, Ui.Text(string.Join(" · ", new[] { statusText, creator, Ui.When(when), langs }.Where(x => !string.IsNullOrEmpty(x))), "footnote"), actions);
            Body.Children.Add(Ui.Card(row));
        }
        if (site.SetIsOn("editorial")) await ScheduleAsync(site, contentId, versions);
    }

    async Task ScheduleAsync(SiteContext site, int contentId, IReadOnlyList<JsonNode?> versions)
    {
        try
        {
            var schedule = await site.Editorial.ScheduleAsync(contentId);
            if (!(schedule.Bool("available") ?? false)) return;
            var draft = versions.FirstOrDefault(v => (v.Str("status") ?? "").Equals("draft", StringComparison.OrdinalIgnoreCase)).Int("version");
            Body.Children.Add(Ui.Heading(S["winSchedule"], 2));
            var publishAt = new CalendarDatePicker { Header = S["winPublishAt"] };
            var takeDown = new CalendarDatePicker { Header = S["winTakeDownAt"] };
            Body.Children.Add(Ui.Row(12, publishAt, takeDown, Ui.Button(S["actionSave"], "calendar", async () =>
            {
                if (draft is not { } d) { Toast(S["emptyDrafts"], InfoBarSeverity.Warning); return; }
                try
                {
                    await site.Editorial.SetScheduleAsync(contentId, d, publishAt.Date, takeDown.Date, clearTakeDown: false);
                    Toast(S["winDone"]);
                }
                catch (Exception e) { ToastError(e); }
            })));
        }
        catch (Exception) { }
    }

    async Task CompareAsync(SiteContext site, int contentId)
    {
        if (_selected.Count != 2) { Toast(S["versionsSelectTwo"], InfoBarSeverity.Informational); return; }
        var from = _selected.Min();
        var to = _selected.Max();
        try
        {
            var diff = await site.Editorial.DiffAsync(contentId, from, to);
            var panel = new StackPanel { Spacing = 12 };
            foreach (var f in diff.Get("fields").Array().Concat(diff.Items()).Distinct())
            {
                var id = f.Str("identifier") ?? "";
                var changed = f.Bool("changed") ?? true;
                panel.Children.Add(Ui.Text(FieldInterpreter.Humanize(id) + (changed ? "" : " · " + S["versionsUnchanged"]), "bodyStrong"));
                if (!changed) continue;
                var before = Ui.Text(Plain(f.Get("from")), "body", "danger", selectable: true);
                var after = Ui.Text(Plain(f.Get("to")), "body", "success", selectable: true);
                AutomationProperties.SetName(before, S.Get("versionsNumber", ("number", from)) + ": " + before.Text);
                AutomationProperties.SetName(after, S.Get("versionsNumber", ("number", to)) + ": " + after.Text);
                panel.Children.Add(Ui.Row(4, Ui.Icon("remove", brush: "danger"), before));
                panel.Children.Add(Ui.Row(4, Ui.Icon("add", brush: "success"), after));
            }
            var dialog = new ContentDialog
            {
                XamlRoot = XamlRoot,
                Title = S["versionsCompare"] + $": {from} → {to}",
                Content = new ScrollViewer { Content = panel, MaxHeight = 600 },
                CloseButtonText = S["actionClose"],
            };
            await dialog.ShowAsync();
        }
        catch (Exception e) { ToastError(e); }
    }

    static string Plain(JsonNode? n) => n.Str("text") ?? (n.Str("html") is { } h ? RichTextParser.PlainText(RichTextParser.Parse(h)) : n.Describe());
}
