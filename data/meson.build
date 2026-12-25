install_data(app_id + '.desktop', install_dir: get_option('datadir') / 'applications')
install_data(app_id + '.metainfo.xml', install_dir: get_option('datadir') / 'metainfo')
install_data(app_id + '.gschema.xml', install_dir: get_option('datadir') / 'glib-2.0' / 'schemas')
# Starts the app for a call to its API. Flatpak exports it.
configure_file(
    input: app_id + '.service.in',
    output: app_id + '.service',
    configuration: {'bindir': get_option('prefix') / get_option('bindir')},
    install_dir: get_option('datadir') / 'dbus-1' / 'services'
)
# "File History…" in Files. Flatpak exports it; Contractor grants the app what was clicked.
install_data(app_id + '.history.contract', install_dir: get_option('datadir') / 'contractor')

foreach size : ['16', '24', '32', '48', '64', '128']
    install_data(
        'icons' / size + '.svg',
        rename: app_id + '.svg',
        install_dir: get_option('datadir') / 'icons' / 'hicolor' / '@0@x@0@'.format(size) / 'apps'
    )
endforeach
install_data(
    'icons' / 'symbolic.svg',
    rename: app_id + '-symbolic.svg',
    install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'symbolic' / 'apps'
)

# What the computer installs from this app (oculus-app-services). flatpak-remote signs these two folders' files.
install_data('policy.ini', install_dir: get_option('datadir') / 'oculus-service')
install_data(
    '..' / 'service' / 'strata-helper', '..' / 'service' / 'strata-service',
    install_dir: get_option('libexecdir'),
    install_mode: 'rwxr-xr-x'
)
