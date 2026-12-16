# The white-label configuration and the GraphQL documents of the repository go into the resources.
graphql_dir = repo_root / 'contract' / 'graphql'
copied = []
foreach f : ['session.graphql', 'content.graphql', 'locations.graphql', 'media.graphql']
  copied += configure_file(input: graphql_dir / f, output: f, copy: true)
endforeach
copied += configure_file(input: app_config, output: 'app.config.json', copy: true)
copied += configure_file(input: 'style.css', output: 'style.css', copy: true)
copied += configure_file(input: repo_root / 'LICENSE', output: 'LICENSE.txt', copy: true)
# The build-info file of spec S2, written at every build from the version and git
copied += custom_target('build-info',
  output: 'build_info.json',
  command: [python, files('../build-aux/build_info.py'), meson.project_version(), repo_root, '@OUTPUT@'],
  build_always_stale: true)

gresource_xml = configure_file(
  input: 'exponential.gresource.xml.in',
  output: 'exponential.gresource.xml',
  configuration: {'RESOURCE_PATH': '/' + app_id.replace('.', '/')})

resources = gnome.compile_resources('exponential-resources', gresource_xml,
  source_dir: meson.current_build_dir(),
  dependencies: copied,
  c_name: 'exp_resources')

desktop_conf = configuration_data()
desktop_conf.set('APP_ID', app_id)
desktop_conf.set('URL_SCHEME', run_command(python, '-c',
  'import json,sys; c=json.load(open(sys.argv[1])); print((c.get("app") or {}).get("urlScheme") or "earth.exponential.app")',
  app_config, check: true).stdout().strip())
desktop_conf.set('APP_NAME', run_command(python, '-c',
  'import json,sys; c=json.load(open(sys.argv[1])); print((c.get("app") or {}).get("name") or "Exponential")',
  app_config, check: true).stdout().strip())

desktop_in = configure_file(input: 'app.desktop.in', output: app_id + '.desktop.in', configuration: desktop_conf)
desktop_file = i18n.merge_file(
  input: desktop_in,
  output: app_id + '.desktop',
  type: 'desktop',
  po_dir: '../po',
  install: true,
  install_dir: datadir / 'applications')

metainfo_in = configure_file(input: 'app.metainfo.xml.in', output: app_id + '.metainfo.xml.in', configuration: desktop_conf)
metainfo_file = i18n.merge_file(
  input: metainfo_in,
  output: app_id + '.metainfo.xml',
  po_dir: '../po',
  install: true,
  install_dir: datadir / 'metainfo')

desktop_validate = find_program('desktop-file-validate', required: false)
if desktop_validate.found()
  test('desktop-file', desktop_validate, args: [desktop_file], suite: 'data')
endif
appstreamcli = find_program('appstreamcli', required: false)
if appstreamcli.found()
  test('metainfo', appstreamcli, args: ['validate', '--no-net', '--explain', metainfo_file], suite: 'data')
endif

# The app icon is the brand master of the repository (design/brand); a white-label build replaces that folder.
install_data(files('../../../design/brand/mark.svg'), rename: app_id + '.svg', install_dir: datadir / 'icons' / 'hicolor' / 'scalable' / 'apps')
install_data(files('../../../design/brand/app-icon-512.png'), rename: app_id + '.png', install_dir: datadir / 'icons' / 'hicolor' / '512x512' / 'apps')
install_data('icons/app-symbolic.svg', rename: app_id + '-symbolic.svg', install_dir: datadir / 'icons' / 'hicolor' / 'symbolic' / 'apps')
