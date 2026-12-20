schedule_test = executable(
    'schedule-test',
    'ScheduleTest.vala', schedule_source,
    dependencies: [dependency('glib-2.0'), dependency('gobject-2.0')]
)
test('schedule', schedule_test)
test('helper', find_program('python3'), args: ['-m', 'unittest', 'discover', '-s', meson.current_source_dir()])
test('paths', executable('paths-test', 'PathsTest.vala', paths_source, dependencies: [dependency('glib-2.0'), dependency('gobject-2.0')]))
