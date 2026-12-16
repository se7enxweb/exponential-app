// SPDX-License-Identifier: GPL-2.0-or-later
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// The generated build-info file of spec S2 (`assets/build/build_info.json`, written by tool/build_info.py).
class BuildInfo {
  const BuildInfo({
    required this.version,
    required this.line,
    this.branch,
    this.commit,
    this.tag,
    required this.released,
    this.buildDate,
    this.contributors = const [],
  });

  final String version;
  final String line;
  final String? branch;
  final String? commit;
  final String? tag;
  final String released;
  final DateTime? buildDate;
  final List<String> contributors;

  bool get isRelease => tag != null;

  /// The year of the build (or the release), the end of the copyright span.
  int get year => (DateTime.tryParse(released) ?? buildDate ?? DateTime.now()).year;

  /// `0.1 · main · a1b2c3d`
  String get branchVersion => [line, branch, commit].whereType<String>().join(' · ');

  factory BuildInfo.fromJson(Map<String, dynamic> j) => BuildInfo(
        version: j['version'] as String? ?? '0.0.0',
        line: j['line'] as String? ?? '',
        branch: j['branch'] as String?,
        commit: j['commit'] as String?,
        tag: j['tag'] as String?,
        released: j['released'] as String? ?? '',
        buildDate: DateTime.tryParse(j['buildDate'] as String? ?? ''),
        contributors: (j['contributors'] as List?)?.whereType<String>().toList() ?? const [],
      );

  static const unknown = BuildInfo(version: '0.0.0', line: '0.0', released: '');

  static Future<BuildInfo> load() async {
    try {
      return BuildInfo.fromJson(jsonDecode(await rootBundle.loadString('assets/build/build_info.json')) as Map<String, dynamic>);
    } catch (_) {
      return unknown;
    }
  }
}

/// `Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors`
String copyrightLine(int startYear, int year, String holder) =>
    'Copyright (C) ${startYear == year ? '$year' : '$startYear - $year'} $holder and contributors';
