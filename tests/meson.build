# The plug's own sources, driven against stand-ins for mutter and the other services on a private bus
test_schemas = custom_target(
    'gschemas.compiled',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.project_source_root() / 'data'],
    build_by_default: false,
)

display_test = executable(
    'display-test',
    'DisplayTest.vala',
    'FakeServices.vala',
    plug_files,
    config_file,
    gresource,
    dependencies: [plug_deps, meson.get_compiler('c').find_library('m')],
    build_by_default: false,
    install: false,
)

# One program per area: the monitor manager is a singleton that reads the screens once
foreach area : ['model', 'view', 'pages']
    test(area, display_test,
        args: [area],
        depends: test_schemas,
        env: [
            'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
            'GSETTINGS_BACKEND=memory',
        ],
    )
endforeach
