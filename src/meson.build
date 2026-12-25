plug_files = files(
    'Utils.vala',
    'SettingsDaemon.vala',
    'DisplayPlug.vala',
    'Interfaces/NightLightManager.vala',
    'Interfaces/MutterDisplayConfig.vala',
    'Interfaces/SensorManager.vala',
    'Objects/VirtualMonitor.vala',
    'Objects/MonitorMode.vala',
    'Objects/MonitorManager.vala',
    'Objects/Monitor.vala',
    'Objects/MonitorLayoutManager.vala',
    'Views/NightLightView.vala',
    'Views/DisplaysView.vala',
    'Views' / 'FiltersView.vala',
    'Widgets/DisplayWidget.vala',
    'Widgets/DisplaysOverlay.vala',
    'Widgets' / 'MonitorLabel.vala',
    'Widgets' / 'CastScreenButton.vala',
)

switchboard_dep = dependency('switchboard-3')
switchboard_plugsdir = switchboard_dep.get_variable('plugsdir', pkgconfig_define: ['libdir', libdir])

plug_deps = [
    dependency('glib-2.0'),
    dependency('gio-2.0'),
    dependency('gobject-2.0'),
    dependency('granite-7', version: '>=7.7.0'),
    dependency('marble-7'),
    dependency('marble-core-1'),  # for the types in Marble's vapi
    dependency('gtk4'),
    dependency('gtk4-x11'),
    dependency('json-glib-1.0'),
    dependency('libadwaita-1'),
    dependency('pantheon-wayland-1'),
    meson.get_compiler('vala').find_library('posix'),
    switchboard_dep
]

shared_module(
    meson.project_name(),
    plug_files,
    config_file,
    gresource,
    dependencies: plug_deps,
    install: true,
    install_dir : switchboard_plugsdir / 'hardware'
)
