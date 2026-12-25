schedule_source = files('Schedule.vala')
paths_source = files('Paths.vala')

strata = executable(
    app_id,
    'Application.vala',
    'Client.vala',
    'ColumnsView.vala',
    'HistoryDialog.vala',
    'LocationBar.vala',
    'MainWindow.vala',
    'SnapshotsApi.vala',
    'ScheduleDialog.vala',
    schedule_source,
    paths_source,
    dependencies: [
        dependency('glib-2.0', version: '>= 2.80'),
        dependency('gtk4', version: '>= 4.14'),
        dependency('granite-9'),
        dependency('json-glib-1.0')
    ],
    install: true
)
