# The logic without widgets: built once, linked into the app and into the tests.
core_sources = files(
  'contrast.vala',
  'pkce.vala',
  'config.vala',
  'routes.vala',
  'errors.vala',
  'fieldvalue.vala',
  'richtext.vala',
  'cache.vala',
)

core_deps = [glib_dep, gio_dep, json_dep, sqlite_dep, dependency('gobject-2.0'), meson.get_compiler('c').find_library('m')]

core_lib = static_library('exponential-core', core_sources,
  dependencies: core_deps,
  vala_header: 'exponential-core.h',
  vala_vapi: 'exponential-core.vapi',
  c_args: ['-w'])
core_dep = declare_dependency(link_with: core_lib, dependencies: core_deps,
  include_directories: include_directories('.'))

app_sources = files(
  'main.vala',
  'application.vala',
  'secrets.vala',
  'store.vala',
  'http.vala',
  'loopback.vala',
  'auth.vala',
  'drafts.vala',
  'workspace.vala',
  'ui/util.vala',
  'ui/page.vala',
  'ui/window.vala',
  'ui/render.vala',
  'ui/reader.vala',
  'ui/editors.vala',
  'ui/richtexteditor.vala',
  'ui/editor.vala',
  'ui/admin.vala',
  'ui/dialogs.vala',
  'ui/doclinks.vala',
  'ui/about.vala',
  'config.vapi',
)

executable('exponential-app-gnome', app_sources + resources,
  dependencies: [core_dep, gtk_dep, adw_dep, soup_dep, secret_dep, expclient_dep],
  vala_args: ['--target-glib=2.78', '--gresourcesdir=' + meson.project_build_root() / 'data'],
  c_args: ['-w'],
  install: true)
