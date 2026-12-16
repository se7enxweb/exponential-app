project('exponential-app-gnome', ['vala', 'c'],
  version: '0.1.0',
  license: 'GPL-2.0-or-later',
  meson_version: '>= 1.1.0',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'])

app_id = get_option('app_id')
app_config = get_option('app_config')
if app_config == ''
  app_config = meson.project_source_root() / '..' / '..' / 'config' / 'app.config.json'
endif
repo_root = meson.project_source_root() / '..' / '..'

i18n = import('i18n')
gnome = import('gnome')
python = import('python').find_installation('python3')

glib_dep = dependency('glib-2.0', version: '>= 2.78')
gio_dep = dependency('gio-2.0', version: '>= 2.78')
gtk_dep = dependency('gtk4', version: '>= 4.14')
adw_dep = dependency('libadwaita-1', version: '>= 1.5')
soup_dep = dependency('libsoup-3.0', version: '>= 3.4')
json_dep = dependency('json-glib-1.0', version: '>= 1.6')
sqlite_dep = dependency('sqlite3', version: '>= 3.31')
secret_dep = dependency('libsecret-1', version: '>= 0.20')
# The generated client of the core content contract (models; see README "Client gaps" for the transport).
expclient_proj = subproject('exponentialcms-client')
expclient_dep = declare_dependency(link_with: expclient_proj.get_variable('lib'),
  compile_args: ['-I' + meson.project_build_root() / 'subprojects' / 'exponentialcms-client'],
  dependencies: [glib_dep, dependency('gobject-2.0'), json_dep, soup_dep])

# The white-label configuration decides the brand; the build refuses a primary color that cannot be made accessible.
brand_check = run_command(python, files('build-aux/brand_check.py'), app_config, check: false)
if brand_check.returncode() != 0
  error('White-label configuration rejected: ' + brand_check.stderr().strip())
endif
message(brand_check.stdout().strip())

prefix = get_option('prefix')
localedir = prefix / get_option('localedir')
datadir = prefix / get_option('datadir')

conf = configuration_data()
conf.set_quoted('APP_ID', app_id)
conf.set_quoted('VERSION', meson.project_version())
conf.set_quoted('GETTEXT_PACKAGE', 'exponential-app-gnome')
conf.set_quoted('LOCALEDIR', localedir)
conf.set_quoted('RESOURCE_PATH', '/' + app_id.replace('.', '/'))
config_h = configure_file(output: 'config.h', configuration: conf)
add_project_arguments('-include', 'config.h', '-DGETTEXT_PACKAGE="exponential-app-gnome"', language: 'c')
add_project_arguments('-I' + meson.project_build_root(), language: 'c')
add_project_arguments('--vapidir', meson.project_source_root() / 'src', language: 'vala')

subdir('data')
subdir('src')
subdir('po')
subdir('tests')

gnome.post_install(glib_compile_schemas: false, gtk_update_icon_cache: true, update_desktop_database: true)
