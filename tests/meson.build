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
