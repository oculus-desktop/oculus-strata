schedule_test = executable(
    'schedule-test',
    'ScheduleTest.vala', schedule_source,
    dependencies: [dependency('glib-2.0'), dependency('gobject-2.0')]
)
test('schedule', schedule_test)
test('helper', find_program('python3'), args: ['-m', 'unittest', 'discover', '-s', meson.current_source_dir()])
test('paths', executable('paths-test', 'PathsTest.vala', paths_source, dependencies: [dependency('glib-2.0'), dependency('gobject-2.0')]))

# The client and the windows built on it, against stand-ins for Strata's manager and the schedules service
test('app', executable(
    'app-test',
    'AppTest.vala',
    'Fakes.vala',
    meson.project_source_root() / 'src' / 'Client.vala',
    meson.project_source_root() / 'src' / 'ColumnsView.vala',
    meson.project_source_root() / 'src' / 'HistoryDialog.vala',
    meson.project_source_root() / 'src' / 'LocationBar.vala',
    meson.project_source_root() / 'src' / 'ScheduleDialog.vala',
    schedule_source,
    paths_source,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('gtk4'),
        dependency('granite-9'),
        dependency('json-glib-1.0')
    ],
    build_by_default: false
))

# The main window, against the same stand-ins
window_schemas = custom_target('window-schemas',
    input: meson.project_source_root() / 'data' / 'com.oculusdesktop.strata.gschema.xml',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.project_source_root() / 'data'],
    build_by_default: false
)
test('window', executable(
    'window-test',
    'WindowTest.vala',
    'Fakes.vala',
    meson.project_source_root() / 'src' / 'Client.vala',
    meson.project_source_root() / 'src' / 'ColumnsView.vala',
    meson.project_source_root() / 'src' / 'HistoryDialog.vala',
    meson.project_source_root() / 'src' / 'LocationBar.vala',
    meson.project_source_root() / 'src' / 'MainWindow.vala',
    meson.project_source_root() / 'src' / 'ScheduleDialog.vala',
    schedule_source,
    paths_source,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('gtk4'),
        dependency('granite-9'),
        dependency('json-glib-1.0')
    ],
    build_by_default: false
), depends: window_schemas, env: [
    'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
    'GSETTINGS_BACKEND=memory'
])

# What programs outside the sandbox may ask for, against a stand-in manager on a private bus
test('snapshots-api', executable(
    'snapshots-api-test',
    'SnapshotsApiTest.vala',
    meson.project_source_root() / 'src' / 'SnapshotsApi.vala',
    meson.project_source_root() / 'src' / 'Client.vala',
    schedule_source,
    dependencies: [
        dependency('glib-2.0'),
        dependency('gio-2.0'),
        dependency('gobject-2.0'),
        dependency('granite-9'),
        dependency('json-glib-1.0')
    ],
    build_by_default: false
), env: ['STRATA_BINARY=' + strata.full_path()], depends: strata, protocol: 'tap', timeout: 60)
