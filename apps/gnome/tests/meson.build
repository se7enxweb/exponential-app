if get_option('tests')
  unit_tests = ['pkce', 'contrast', 'config', 'routes', 'errors', 'fieldvalue', 'richtext', 'cache']
  foreach t : unit_tests
    exe = executable('test-' + t, 'test_' + t + '.vala',
      dependencies: [core_dep],
      vala_args: ['--vapidir', meson.project_build_root() / 'src'],
      c_args: ['-w'])
    test(t, exe, suite: 'unit', env: ['LANGUAGE=C', 'LC_ALL=C.UTF-8', 'SRCDIR=' + repo_root])
  endforeach

  # The transport against a stand-in installation (mock_server.py), never a live site.
  client_test = executable('test-client', 'test_client.vala',
    meson.project_source_root() / 'src' / 'http.vala',
    meson.project_source_root() / 'src' / 'secrets.vala',
    meson.project_source_root() / 'src' / 'store.vala',
    meson.project_source_root() / 'src' / 'loopback.vala',
    meson.project_source_root() / 'src' / 'drafts.vala',
    dependencies: [core_dep, soup_dep, secret_dep, expclient_dep],
    c_args: ['-w'])
  test('client', client_test, suite: 'integration',
    env: ['LANGUAGE=C', 'LC_ALL=C.UTF-8', 'MOCK_SERVER=' + meson.current_source_dir() / 'mock_server.py',
          'CONTENT_GRAPHQL=' + repo_root / 'contract' / 'graphql' / 'content.graphql'],
    timeout: 60)

  # spec S2 required test: the About sections render the documentation and the online apps (needs a display:
  # xvfb-run when there is none; skipped, exit 77, without either).
  doclinks_test = executable('test-doclinks', 'test_doclinks.vala',
    meson.project_source_root() / 'src' / 'ui' / 'doclinks.vala',
    dependencies: [core_dep, gtk_dep, adw_dep],
    c_args: ['-w'])
  xvfb_run = find_program('xvfb-run', required: false)
  if xvfb_run.found()
    test('doclinks', xvfb_run, args: ['-a', doclinks_test], suite: 'ui',
      env: ['LANGUAGE=C', 'LC_ALL=C.UTF-8', 'SRCDIR=' + repo_root, 'GSK_RENDERER=cairo'])
  else
    test('doclinks', doclinks_test, suite: 'ui', env: ['LANGUAGE=C', 'LC_ALL=C.UTF-8', 'SRCDIR=' + repo_root])
  endif

  test('brand-check', python, args: [meson.project_source_root() / 'build-aux' / 'brand_check_test.py'], suite: 'unit')
endif
