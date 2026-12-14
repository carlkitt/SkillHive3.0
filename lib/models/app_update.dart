/// A version of the app: pubspec.yaml's `2.0.1+3`.
///
/// Two versions compare on the three numbers first, and on the build number (after the plus)
/// only when both know theirs: a build that can't say which packaging it is must not be told,
/// every hour, that it is one behind.
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch, {this.build});

  final int major;
  final int minor;
  final int patch;

  /// The number after the plus, or null where it wasn't given.
  final int? build;

  static final _shape = RegExp(r'^\s*(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?\s*$');

  /// Reads `2.0.1` or `2.0.1+3`, or `2.0.1` with [build] given on its own (as package_info_plus
  /// reports the two halves). Null for anything else.
  static AppVersion? tryParse(String? text, {String? build}) {
    if (text == null) return null;
    final match = _shape.firstMatch(text);
    if (match == null) return null;
    final buildText = (match.group(4) ?? build)?.trim();
    return AppVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      build: buildText == null || buildText.isEmpty ? null : int.tryParse(buildText),
    );
  }

  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (build == null || other.build == null) return 0;
    return build!.compareTo(other.build!);
  }

  /// The three numbers, which is how people refer to a version.
  String get label => '$major.$minor.$patch';

  /// [label] when said next to [other], or `2.0.1+3` when the two share their three numbers: two
  /// builds of one version are told apart by their build numbers.
  String labelBeside(AppVersion? other) => other != null && other.label == label ? toString() : label;

  @override
  String toString() => build == null ? label : '$label+$build';

  @override
  bool operator ==(Object other) =>
      other is AppVersion && major == other.major && minor == other.minor && patch == other.patch && build == other.build;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);
}

/// What one line of a release did. Each has its own banner on the update card, so the kind is
/// read before the sentence.
enum UpdateChangeKind {
  feature('NEW'),
  change('CHANGED'),
  fix('FIXED'),
  removal('REMOVED');

  const UpdateChangeKind(this.label);

  /// The banner's word.
  final String label;

  /// "2 new", "1 fix": how a count of them is said.
  String count(int n) => switch (this) {
    feature => '$n new',
    change => n == 1 ? '1 change' : '$n changes',
    fix => n == 1 ? '1 fix' : '$n fixes',
    removal => n == 1 ? '1 removal' : '$n removals',
  };

  /// A kind this build has never heard of is still listed (as a change): it happened either way.
  static UpdateChangeKind read(Object? wire) => switch (wire) {
    'feature' => feature,
    'fix' => fix,
    'removal' => removal,
    _ => change,
  };
}

/// One thing a release did: its kind, the screen it lands on, and the sentence that says it.
class UpdateChange {
  const UpdateChange({required this.kind, required this.summary, this.area});

  final UpdateChangeKind kind;
  final String summary;

  /// "Wallet", "HiveChat": where to go and look. Null when it is the whole app.
  final String? area;

  /// Null for an entry with nothing to say (left out rather than printing a banner over a blank).
  static UpdateChange? tryRead(Object? entry) {
    if (entry is! Map) return null;
    final summary = (entry['summary'] as String? ?? '').trim();
    if (summary.isEmpty) return null;
    final area = (entry['area'] as String? ?? '').trim();
    return UpdateChange(kind: UpdateChangeKind.read(entry['kind']), summary: summary, area: area.isEmpty ? null : area);
  }
}

/// A newer build of the app, as `GET /updates/latest` describes it: what it is, where to fetch
/// it, and the SHA-256 every byte of the download is checked against before it is installed.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.file,
    required this.url,
    required this.sha256,
    required this.size,
    this.publishedAt,
    this.notes = '',
    this.changes = const [],
  });

  final AppVersion version;

  /// The file name it is saved under.
  final String file;

  /// A path on the SkillHive server, resolved against the API's address.
  final String url;

  /// Lower-case hex.
  final String sha256;

  /// Bytes, for the progress bar when the download doesn't say its length.
  final int size;
  final DateTime? publishedAt;

  /// One line about the release as a whole. Often empty.
  final String notes;

  /// What the release did, in the order it should be read.
  final List<UpdateChange> changes;

  /// "2 new, 1 fix": the release counted by kind, in banner order.
  String get changeSummary {
    final counts = <UpdateChangeKind, int>{};
    for (final change in changes) {
      counts[change.kind] = (counts[change.kind] ?? 0) + 1;
    }
    return [for (final kind in UpdateChangeKind.values) if (counts[kind] != null) kind.count(counts[kind]!)].join(', ');
  }

  static final _sha256 = RegExp(r'^[0-9a-f]{64}$');
  static final _fileName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$');

  /// Throws [FormatException] for a description the app can't act on: no version it can read,
  /// nowhere to fetch from, nothing to check against, or a file name that isn't a plain name.
  factory AppUpdate.fromJson(Map<String, dynamic> json) {
    final version = AppVersion.tryParse(json['version'] as String?, build: (json['build'] as num?)?.toInt().toString());
    final file = json['file'] as String? ?? '';
    final url = json['url'] as String? ?? '';
    final sha256 = (json['sha256'] as String? ?? '').toLowerCase();
    if (version == null || !_fileName.hasMatch(file) || url.isEmpty || !_sha256.hasMatch(sha256)) {
      throw const FormatException('Not an update this app can act on');
    }
    return AppUpdate(
      version: version,
      file: file,
      url: url,
      sha256: sha256,
      size: (json['size'] as num?)?.toInt() ?? 0,
      publishedAt: DateTime.tryParse(json['publishedAt'] as String? ?? '')?.toLocal(),
      notes: (json['notes'] as String? ?? '').trim(),
      // An unreadable line is dropped rather than failing the whole update.
      changes: [for (final entry in (json['changes'] as List?) ?? const []) ?UpdateChange.tryRead(entry)],
    );
  }
}
