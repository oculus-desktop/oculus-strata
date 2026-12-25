// The main window: the snapshots it lists, browsing one, and what its buttons ask Strata's manager to do

static Gtk.Application application;

static Strata.MainWindow window;

static string snapshots_json (string extra, int64 first, int64 second) {
    return """{"supported": true, "free": 5000, "keep": {"daily": 3}, %s,
        "snapshots": [{"name": "old", "kind": "daily", "comment": "", "time": %s},
                      {"name": "new", "kind": "manual", "comment": "before update", "time": %s}]}""".printf (
        extra, first.to_string (), second.to_string ());
}

static void show_window () {
    window = new Strata.MainWindow (application, client);
    window.present ();
}

static Gtk.Stack pages () {
    var found = all (window, typeof (Gtk.Stack));
    foreach (unowned var widget in found.data) {
        if (((Gtk.Stack) widget).get_child_by_name ("unreachable") != null) {
            return (Gtk.Stack) widget;
        }
    }
    assert_not_reached ();
}

static Gtk.Stack views () {
    var found = all (window, typeof (Gtk.Stack));
    foreach (unowned var widget in found.data) {
        if (((Gtk.Stack) widget).get_child_by_name ("columns") != null) {
            return (Gtk.Stack) widget;
        }
    }
    assert_not_reached ();
}

static Gtk.ListBox snapshots () {
    var found = all (window, typeof (Gtk.ListBox));
    foreach (unowned var widget in found.data) {
        if (widget.has_css_class ("snapshot-list")) {
            return (Gtk.ListBox) widget;
        }
    }
    assert_not_reached ();
}

static Gtk.MultiSelection files () {
    var view = (Gtk.ColumnView) all (window, typeof (Gtk.ColumnView))[0];
    return (Gtk.MultiSelection) view.model;
}

static void wait_for_files (string expected) {
    wait_for (() => names (files ()) == expected);
}

// The list, once the window has read the newest snapshot
static void open_window () {
    show_window ();
    wait_for (() => pages ().visible_child_name == "main");
    wait_for_files ("Docs;Music;notes.txt;");
}

static bool enabled (string action) {
    return ((SimpleAction) window.lookup_action (action)).enabled;
}

static void run_action (string action) {
    assert_true (enabled (action));
    window.lookup_action (action).activate (null);
}

static Granite.MessageDialog? dialog_titled (string title) {
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var dialog = toplevels.get_item (i) as Granite.MessageDialog;
        if (dialog != null && dialog.visible && dialog.primary_text.has_prefix (title)) {
            return dialog;
        }
    }
    return null;
}

static Granite.MessageDialog wait_for_dialog (string title) {
    wait_for (() => dialog_titled (title) != null);
    return dialog_titled (title);
}

static void says_toast (string text) {
    wait_for (() => {
        var toasts = all (window, typeof (Granite.Toast));
        return ((Granite.Toast) toasts[0]).title == text;
    });
}

static void lists_snapshots () {
    open_window ();
    // Newest first, and chosen
    assert_cmpint (snapshots ().get_selected_row ().get_index (), EQ, 0);
    assert_true (has_text (snapshots ().get_row_at_index (0), "before update"));
    assert_true (has_text (snapshots ().get_row_at_index (1), "Daily"));
    assert_true (has_text (window, "free on this disk"));
    assert_true (called (manager.calls, "ListDirectory new ''"));
    assert_true (window.title.has_suffix ("Strata"));
    assert_true (enabled ("delete-snapshot"));
    assert_false (enabled ("restore"));
    assert_false (enabled ("back"));
    assert_false (enabled ("up"));
}

static void days_and_next_run () {
    var now = new DateTime.now_local ();
    manager.status_json = snapshots_json ("\"rollback\": null", now.add_days (-1).to_unix (), now.to_unix ());
    open_window ();
    assert_true (has_text (snapshots (), "Today"));
    assert_true (has_text (snapshots (), "Yesterday"));
    // The fake's soonest run is long past, so it is named by its day
    wait_for (() => has_text (window, "Next snapshot "));
}

static void browsing () {
    open_window ();
    // Folders open; files do not
    files ().select_item (2, true);
    assert_true (enabled ("open-item"));
    run_action ("open-item");
    assert_false (enabled ("back"));

    files ().select_item (0, true);
    run_action ("open-item");
    wait_for_files ("Old;letter;");
    assert_true (called (manager.calls, "ListDirectory new 'Docs'"));
    assert_true (enabled ("back"));
    assert_true (enabled ("up"));

    run_action ("back");
    wait_for_files ("Docs;Music;notes.txt;");
    assert_true (enabled ("forward"));
    run_action ("forward");
    wait_for_files ("Old;letter;");
    run_action ("up");
    wait_for_files ("Docs;Music;notes.txt;");

    // An empty folder says so
    files ().select_item (1, true);
    run_action ("open-item");
    wait_for (() => has_text (window, "This Folder Is Empty"));
}

static void searching_and_changes_only () {
    open_window ();
    var entry = (Gtk.SearchEntry) all (window, typeof (Gtk.SearchEntry))[0];
    run_action ("search");
    entry.text = "NOTE";
    wait_for_files ("notes.txt;");
    entry.text = "nothing at all";
    wait_for (() => has_text (window, "No Matching Files"));
    entry.text = "";
    wait_for_files ("Docs;Music;notes.txt;");

    window.lookup_action ("changed-only").activate (null);
    wait_for_files ("Docs;notes.txt;");
    window.lookup_action ("changed-only").activate (null);
    wait_for_files ("Docs;Music;notes.txt;");
}

static void other_views () {
    open_window ();
    window.lookup_action ("view-mode").activate (new Variant.string ("grid"));
    assert_cmpstr (views ().visible_child_name, EQ, "grid");
    wait_for (() => has_text (views ().visible_child, "notes.txt"));

    manager.calls.remove_range (0, manager.calls.length);
    window.lookup_action ("view-mode").activate (new Variant.string ("columns"));
    assert_cmpstr (views ().visible_child_name, EQ, "columns");
    wait_for (() => called (manager.calls, "ListDirectory new ''"));
    var columns = (Strata.ColumnsView) all (window, typeof (Strata.ColumnsView))[0];
    wait_for (() => has_text (columns, "notes.txt"));
    wait_for (() => columns.active_selection != null && columns.active_selection.get_n_items () == 3);
    columns.active_selection.select_item (2, true);
    assert_true (enabled ("restore"));
    window.lookup_action ("view-mode").activate (new Variant.string ("list"));
    wait_for_files ("Docs;Music;notes.txt;");
}

static void restoring () {
    open_window ();
    files ().select_item (0, true);
    files ().select_item (2, false);
    assert_nonnull (button (window, "Restore 2 Items"));
    assert_false (enabled ("history"));
    run_action ("restore");
    says_toast ("Restored. What was there before is kept beside it, marked “before restore”.");
    assert_true (called (manager.calls, "Restore new Docs"));
    assert_true (called (manager.calls, "Restore new notes.txt"));

    wait_for_files ("Docs;Music;notes.txt;");
    manager.refuse = "Restore";
    files ().select_item (2, true);
    run_action ("restore");
    var failed = wait_for_dialog ("Could not restore");
    failed.response (Gtk.ResponseType.CLOSE);
    assert_false (failed.visible);
}

static void history_of_a_file () {
    manager.history_json = """{"current": {"present": false, "type": null, "size": 0}, "versions": []}""";
    open_window ();
    files ().select_item (2, true);
    run_action ("history");
    wait_for (() => called (manager.calls, "History notes.txt"));
    var toplevels = Gtk.Window.get_toplevels ();
    Strata.HistoryDialog? dialog = null;
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        dialog = dialog ?? toplevels.get_item (i) as Strata.HistoryDialog;
    }
    assert_nonnull (dialog);
    // Closing reads the folder again, in case something was restored
    manager.calls.remove_range (0, manager.calls.length);
    dialog.close ();
    wait_for (() => called (manager.calls, "ListDirectory new ''"));
}

static void snapshot_actions () {
    open_window ();
    run_action ("take");
    says_toast ("Snapshot taken");
    assert_true (called (manager.calls, "CreateSnapshot"));
    run_action ("open-in-files");
    wait_for (() => called (manager.calls, "Browse new"));

    // Saying no does nothing
    run_action ("delete-snapshot");
    wait_for_dialog ("Delete this snapshot?").response (Gtk.ResponseType.CANCEL);
    run_action ("delete-snapshot");
    wait_for_dialog ("Delete this snapshot?").response (Gtk.ResponseType.ACCEPT);
    says_toast ("Snapshot deleted");
    assert_true (called (manager.calls, "DeleteSnapshot new"));

    run_action ("rollback");
    wait_for_dialog ("Roll back your home folder").response (Gtk.ResponseType.ACCEPT);
    wait_for (() => called (manager.calls, "ScheduleRollback new"));
}

static void refusals () {
    open_window ();
    string[] actions = { "take", "open-in-files", "delete-snapshot", "rollback" };
    string[] refused = { "CreateSnapshot", "Browse", "DeleteSnapshot", "ScheduleRollback" };
    string[] confirmations = { "", "", "Delete this snapshot?", "Roll back your home folder" };
    string[] headings = {
        "Could not take a snapshot", "Could not open the snapshot in Files", "Could not delete the snapshot",
        "Could not schedule the rollback"
    };
    for (int i = 0; i < actions.length; i++) {
        manager.refuse = refused[i];
        run_action (actions[i]);
        if (confirmations[i] != "") {
            wait_for_dialog (confirmations[i]).response (Gtk.ResponseType.ACCEPT);
        }
        wait_for_dialog (headings[i]).response (Gtk.ResponseType.CLOSE);
    }

    manager.refuse = "ListDirectory";
    files ().select_item (0, true);
    run_action ("open-item");
    wait_for_dialog ("Could not read the snapshot").response (Gtk.ResponseType.CLOSE);
}

static void typed_folder () {
    open_window ();
    var bar = (Strata.LocationBar) all (window.get_titlebar (), typeof (Strata.LocationBar))[0];
    bar.typed ("Docs");
    wait_for_files ("Old;letter;");
    manager.refuse = "ListDirectory";
    bar.typed ("Gone");
    wait_for_dialog ("That folder is not in this snapshot").response (Gtk.ResponseType.CLOSE);
}

static void pending_rollback () {
    manager.status_json = snapshots_json ("\"rollback\": \"old\"", 1000, 2000);
    open_window ();
    var bar = (Gtk.InfoBar) all (window, typeof (Gtk.InfoBar))[0];
    assert_true (bar.revealed);
    bar.response (Gtk.ResponseType.CANCEL);
    wait_for (() => called (manager.calls, "CancelRollback"));
    bar.response (Gtk.ResponseType.ACCEPT);
    wait_for_dialog ("Restart now?").response (Gtk.ResponseType.ACCEPT);
    wait_for (() => called (manager.calls, "Restart"));

    manager.refuse = "CancelRollback";
    bar.response (Gtk.ResponseType.CANCEL);
    wait_for_dialog ("Could not cancel the rollback").response (Gtk.ResponseType.CLOSE);
    manager.refuse = "Restart";
    bar.response (Gtk.ResponseType.ACCEPT);
    wait_for_dialog ("Restart now?").response (Gtk.ResponseType.ACCEPT);
    wait_for_dialog ("Could not restart").response (Gtk.ResponseType.CLOSE);
}

static void first_and_unsupported () {
    manager.status_json = """{"supported": true, "free": 1, "rollback": null, "keep": {}, "snapshots": []}""";
    show_window ();
    wait_for (() => pages ().visible_child_name == "first");
    assert_true (enabled ("take"));
    assert_false (enabled ("delete-snapshot"));

    var offered = all (pages ().visible_child, typeof (Gtk.Button));
    assert_cmpuint (offered.length, EQ, 2);
    ((Gtk.Button) offered[1]).clicked ();
    wait_for (() => called (manager.calls, "CreateSnapshot"));
    ((Gtk.Button) offered[0]).clicked ();
    wait_for (() => called (timers.calls,
                            "Set snapshot daily [*-*-* 09:30] [] [5min] true"));

    manager.status_json = """{"supported": false, "free": 1, "rollback": null, "keep": {}, "snapshots": []}""";
    manager.changed ();
    wait_for (() => pages ().visible_child_name == "unsupported");
    assert_false (enabled ("take"));
}

static void unreachable_then_lost () {
    manager.refuse = "GetStatus";
    show_window ();
    wait_for (() => pages ().visible_child_name == "unreachable");

    manager.refuse = "";
    manager.changed ();
    wait_for (() => pages ().visible_child_name == "main");
    // Once it has been reached, losing it is said rather than blanking the window
    manager.refuse = "GetStatus";
    manager.changed ();
    wait_for_dialog ("Could not reach Strata’s service").response (Gtk.ResponseType.CLOSE);
    assert_cmpstr (pages ().visible_child_name, EQ, "main");
}

static void schedules_from_menu () {
    open_window ();
    run_action ("schedules");
    var toplevels = Gtk.Window.get_toplevels ();
    Strata.ScheduleDialog? dialog = null;
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        dialog = dialog ?? toplevels.get_item (i) as Strata.ScheduleDialog;
    }
    assert_nonnull (dialog);
    manager.calls.remove_range (0, manager.calls.length);
    dialog.close ();
    wait_for (() => called (manager.calls, "GetStatus"));
}

static void set_up (void* fixture) {
    var settings = new Settings ("com.oculusdesktop.strata");
    foreach (unowned var key in new string[] { "view-mode", "changed-only", "window-maximized" }) {
        settings.reset (key);
    }
}

static void tear_down (void* fixture) {
    close_windows ();
    window = null;
}

public static int main (string[] args) {
    start_services ();
    if (!Gtk.init_check ()) {
        test_bus.stop ();
        return 77;
    }
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    Granite.init ();
    application = new Gtk.Application ("com.oculusdesktop.WindowTest", ApplicationFlags.NON_UNIQUE);
    try {
        application.register ();
    } catch (Error e) {
        error (e.message);
    }

    var suite = new TestSuite ("window");
    suite.add (new TestCase ("snapshots", set_up, (fixture) => lists_snapshots (), tear_down));
    suite.add (new TestCase ("days", set_up, (fixture) => days_and_next_run (), tear_down));
    suite.add (new TestCase ("browsing", set_up, (fixture) => browsing (), tear_down));
    suite.add (new TestCase ("search", set_up, (fixture) => searching_and_changes_only (), tear_down));
    suite.add (new TestCase ("views", set_up, (fixture) => other_views (), tear_down));
    suite.add (new TestCase ("restore", set_up, (fixture) => restoring (), tear_down));
    suite.add (new TestCase ("history", set_up, (fixture) => history_of_a_file (), tear_down));
    suite.add (new TestCase ("actions", set_up, (fixture) => snapshot_actions (), tear_down));
    suite.add (new TestCase ("refusals", set_up, (fixture) => refusals (), tear_down));
    suite.add (new TestCase ("typed-folder", set_up, (fixture) => typed_folder (), tear_down));
    suite.add (new TestCase ("rollback", set_up, (fixture) => pending_rollback (), tear_down));
    suite.add (new TestCase ("first", set_up, (fixture) => first_and_unsupported (), tear_down));
    suite.add (new TestCase ("unreachable", set_up, (fixture) => unreachable_then_lost (), tear_down));
    suite.add (new TestCase ("schedules", set_up, (fixture) => schedules_from_menu (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var result = Test.run ();
    test_bus.stop ();
    return result;
}
