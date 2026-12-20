project(
    'com.oculusdesktop.strata',
    'vala', 'c',
    version: '27.0',
    license: 'GPL-3.0-or-later',
    meson_version: '>= 1.1'
)

app_id = meson.project_name()

add_project_arguments('-DGETTEXT_PACKAGE="@0@"'.format(app_id), language: 'c')

subdir('src')
subdir('data')
subdir('tests')

gnome = import('gnome')
gnome.post_install(glib_compile_schemas: true, gtk_update_icon_cache: true, update_desktop_database: true)
