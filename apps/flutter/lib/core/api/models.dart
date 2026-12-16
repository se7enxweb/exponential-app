// SPDX-License-Identifier: GPL-2.0-or-later

/// A thin view over a content item of the core contract (`Content` of /api/content/v1). The raw map is kept
/// so the field order of the answer (the class order) survives, and unknown datatypes still render.
class Item {
  Item(this.raw);

  final Map<String, dynamic> raw;

  int get id => (raw['id'] as num).toInt();
  String get remoteId => raw['remoteId'] as String? ?? '';
  String get name => raw['name'] as String? ?? '';
  String get classIdentifier => raw['classIdentifier'] as String? ?? '';
  String get className => raw['className'] as String? ?? classIdentifier;
  String get language => raw['language'] as String? ?? '';
  List<String> get languages => (raw['languages'] as List?)?.whereType<String>().toList() ?? const [];
  String get mainLanguage => raw['mainLanguage'] as String? ?? language;
  DateTime? get published => DateTime.tryParse(raw['published'] as String? ?? '');
  DateTime? get modified => DateTime.tryParse(raw['modified'] as String? ?? '');
  String? get url => raw['url'] as String?;
  int? get ownerId => (raw['ownerId'] as num?)?.toInt();
  int? get sectionId => (raw['sectionId'] as num?)?.toInt();
  int? get mainLocationId => (raw['mainLocationId'] as num?)?.toInt();
  Loc? get location => raw['location'] is Map ? Loc((raw['location'] as Map).cast<String, dynamic>()) : null;
  int? get locationId => location?.id ?? mainLocationId;

  Map<String, dynamic> get fields =>
      raw['fields'] is Map ? (raw['fields'] as Map).cast<String, dynamic>() : const <String, dynamic>{};

  /// The first image value among the fields (a map with `url`/`variations`), for thumbnails and heroes.
  ImageValue? get firstImage {
    for (final v in fields.values) {
      final img = ImageValue.tryParse(v);
      if (img != null && img.url != null) return img;
    }
    return null;
  }

  /// A short text for cards: the first rich text or text field.
  String? get summary {
    for (final e in fields.entries) {
      final v = e.value;
      if (v is Map && v['text'] is String && (v['text'] as String).trim().isNotEmpty) return v['text'] as String;
    }
    for (final e in fields.entries) {
      if (e.key.contains('intro') || e.key.contains('description') || e.key.contains('summary')) {
        final v = e.value;
        if (v is String && v.trim().isNotEmpty) return v;
      }
    }
    return null;
  }
}

class Loc {
  Loc(this.raw);
  final Map<String, dynamic> raw;
  int get id => (raw['id'] as num).toInt();
  int? get parentId => (raw['parentId'] as num?)?.toInt();
  int get contentId => (raw['contentId'] as num?)?.toInt() ?? 0;
  int get depth => (raw['depth'] as num?)?.toInt() ?? 0;
  String get pathString => raw['pathString'] as String? ?? '';
  bool get hidden => raw['hidden'] as bool? ?? false;
  bool get invisible => raw['invisible'] as bool? ?? false;
  String? get urlAlias => raw['urlAlias'] as String?;

  /// Location ids of the path, without the top `1`.
  List<int> get pathIds =>
      pathString.split('/').where((s) => s.isNotEmpty).map(int.parse).where((i) => i != 1).toList();
}

class ImageValue {
  ImageValue(this.raw);
  final Map<String, dynamic> raw;

  String? get alt => raw['alt'] as String?;
  String? get url => raw['url'] as String?;
  int? get width => (raw['width'] as num?)?.toInt();
  int? get height => (raw['height'] as num?)?.toInt();

  /// The URL of [alias] when the answer lists it, else the original.
  String? urlFor(String alias) {
    final v = raw['variations'];
    if (v is List) {
      for (final e in v) {
        if (e is Map && e['alias'] == alias && e['url'] is String) return e['url'] as String;
      }
    }
    return url;
  }

  static ImageValue? tryParse(Object? v) {
    if (v is Map && v.containsKey('variations') && v.containsKey('url')) {
      return ImageValue(v.cast<String, dynamic>());
    }
    return null;
  }
}

class ItemPage {
  ItemPage(this.items, {this.nextCursor, this.next});
  final List<Item> items;
  final String? nextCursor;
  final String? next;
  bool get hasMore => nextCursor != null || next != null;
}

/// A class of the contract with its fields (`/classes/{identifier}`).
class ClassInfo {
  ClassInfo(this.raw);
  final Map<String, dynamic> raw;
  String get identifier => raw['identifier'] as String? ?? '';
  String get name => raw['name'] as String? ?? identifier;
  String? get description => raw['description'] as String?;
  bool get container => raw['container'] as bool? ?? false;
  List<FieldDef> get fields =>
      (raw['fields'] as List? ?? const []).whereType<Map>().map((m) => FieldDef(m.cast<String, dynamic>())).toList();
}

class FieldDef {
  FieldDef(this.raw);
  final Map<String, dynamic> raw;
  String get identifier => raw['identifier'] as String? ?? '';
  String get name => raw['name'] as String? ?? identifier;
  String? get description => raw['description'] as String?;
  String get datatype => raw['datatype'] as String? ?? '';
  bool get required => (raw['required'] ?? raw['required_']) as bool? ?? false;
  bool get translatable => raw['translatable'] as bool? ?? true;
  String? get category => raw['category'] as String?;
  List<Option> get options => (raw['options'] as List? ?? const [])
      .whereType<Map>()
      .map((m) => Option('${m['id'] ?? m['identifier'] ?? m['value']}', '${m['name'] ?? m['label'] ?? m['value']}'))
      .toList();
  Map<String, dynamic> get settings =>
      raw['settings'] is Map ? (raw['settings'] as Map).cast<String, dynamic>() : const {};
}

class Option {
  const Option(this.id, this.name);
  final String id;
  final String name;
}

/// The answer of a GraphQL content mutation (`ContentPayload`).
class MutationResult {
  MutationResult(this.status, {this.contentId, this.nodeId, this.version});
  final String status;
  final int? contentId;
  final int? nodeId;
  final int? version;

  factory MutationResult.fromJson(Map<String, dynamic> j) => MutationResult(
        j['status'] as String? ?? 'DONE',
        contentId: (j['contentId'] as num?)?.toInt(),
        nodeId: (j['nodeId'] as num?)?.toInt(),
        version: (j['version'] as num?)?.toInt(),
      );
}

/// What a response said about where it came from (spec 8: stamps and the offline banner).
class Freshness {
  const Freshness({this.fromCache = false, this.offline = false, this.fetchedAt});
  final bool fromCache;
  final bool offline;
  final DateTime? fetchedAt;
}

class Fetched<T> {
  Fetched(this.value, this.freshness);
  final T value;
  final Freshness freshness;
}
