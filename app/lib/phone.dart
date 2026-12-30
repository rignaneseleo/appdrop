import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const privacyUrl = 'https://appdrop.leorigna.com/privacy';

/// What the phone itself allows, from the native side.
class PhoneState {
  PhoneState(Map<Object?, Object?> m)
    : play = m['play'] as bool? ?? false,
      paired = m['paired']! as bool,
      server = m['server'] as String?,
      push = m['push']! as bool,
      canInstall = m['canInstall']! as bool,
      canNotify = m['canNotify']! as bool;

  /// The version from Google Play, which can do less. See [PlayLimits].
  final bool play;
  final bool paired;
  final String? server;
  final bool push;
  final bool canInstall;
  final bool canNotify;
}

class Agent {
  Agent(this.id, this.name);
  final int id;
  final String name;
}

class Release {
  Release(this.json)
    : id = json['id'] as int,
      agent = Agent(json['agent']['id'] as int, json['agent']['name'] as String),
      packageName = json['package_name'] as String,
      label = json['label'] as String,
      versionName = json['version_name'] as String,
      versionCode = json['version_code'] as int,
      permissions = (json['permissions'] as List).cast<String>(),
      newPermissions = (json['new_permissions'] as List).cast<String>(),
      certSha256 = json['cert_sha256'] as String,
      sha256 = json['sha256'] as String,
      size = json['size'] as int,
      note = json['note'] as String,
      status = json['status'] as String,
      errorCode = json['error_code'] as String?,
      error = json['error'] as String?,
      installedVersion = json['installed_version'] as String?,
      isInstalled = json['is_installed'] as bool,
      canOpen = json['can_open'] as bool,
      auto = json['auto'] as bool,
      progress = json['progress'] as int?,
      canShare = json['can_share'] as bool? ?? false,
      createdAt = DateTime.parse(json['created_at'] as String).toLocal(),
      updatedAt = DateTime.parse(json['updated_at'] as String).toLocal();

  final Map<String, dynamic> json;
  final int id;
  final Agent agent;
  final String packageName;
  final String label;
  final String versionName;
  final int versionCode;
  final List<String> permissions;
  final List<String> newPermissions;
  final String certSha256;
  final String sha256;
  final int size;
  final String note;
  final String status;
  final String? errorCode;
  final String? error;
  final String? installedVersion;
  final bool isInstalled;
  final bool canOpen;
  final bool auto;
  final int? progress;
  final bool canShare;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get sizeText => size < 1048576 ? '${(size / 1024).ceil()} KB' : '${(size / 1048576).toStringAsFixed(1)} MB';

  bool get isUpdate => isInstalled;
  bool get isKeyMismatch => errorCode == 'signature_mismatch';

  /// Worth a place on the home screen: on the phone, or needs attention.
  bool get isOnList => isInstalled || status == 'failed';
  bool get isOpen => status == 'pending' || status == 'installing';
}

/// The Kotlin side does the network and install work, so it also runs while this UI is closed.
class Phone extends ChangeNotifier {
  Phone() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await refresh();
    });
  }

  static const _channel = MethodChannel('appdrop');

  PhoneState? state;
  bool get isPlay => state?.play ?? false;
  List<Release> releases = [];
  List<Agent> agents = [];
  String? error;
  bool loaded = false;

  /// A pairing link waiting for the user to confirm it.
  Uri? pairLink;

  bool _busy = false;
  bool _again = false;

  Future<void> refresh() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      state = PhoneState((await _channel.invokeMapMethod<Object?, Object?>('state'))!);
      final link = await _channel.invokeMethod<String>('takePairLink');
      if (link != null) pairLink = Uri.tryParse(link);
      notifyListeners();
      if (state!.paired) {
        final data = jsonDecode((await _channel.invokeMethod<String>('sync'))!) as Map<String, dynamic>;
        releases = [for (final r in data['releases'] as List) Release(r as Map<String, dynamic>)];
        agents = [for (final a in data['agents'] as List) Agent(a['id'] as int, a['name'] as String)];
        loaded = true;
      } else {
        releases = [];
        agents = [];
        loaded = false;
      }
      error = null;
    } on PlatformException catch (e) {
      error = e.code == 'http_401'
          ? 'This phone is no longer paired with the server. Unpair it in settings, then pair it again.'
          : e.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      await refresh();
    }
  }

  /// Runs a native call and refreshes. Returns an error message, or null when it worked.
  Future<String?> _do(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<Object?>(method, args);
      await refresh();
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Something went wrong.';
    }
  }

  Future<String?> pair(String server, String code) => _do('pair', {'server': server, 'code': code});

  /// Pairs with the demo on the relay, which sends a small test app.
  Future<String?> tryDemo() => _do('tryDemo');

  /// The short code to give to the agent. Throws a PlatformException when the relay cannot be reached.
  Future<String> connectCode() async => (await _channel.invokeMethod<String>('connectCode'))!;

  /// Asks whether a server answered the code. If so, [pairLink] is set.
  Future<void> checkOffer() async {
    if (await _channel.invokeMethod<bool>('checkOffer') ?? false) await refresh();
  }

  Future<String?> unpair() => _do('unpair');
  Future<String?> install(Release r, {required bool auto}) =>
      _do('install', {'release': jsonEncode(r.json), 'auto': auto});
  Future<String?> reject(Release r) => _do('reject', {'release': jsonEncode(r.json)});
  Future<String?> setAuto(Release r, bool on) =>
      _do('setAuto', {'package': r.packageName, 'agent': on ? r.agent.id : null});
  Future<String?> revokeAgent(Agent a) => _do('revokeAgent', {'id': a.id});
  Future<List<Release>> history() async {
    final data = jsonDecode((await _channel.invokeMethod<String>('history'))!) as Map<String, dynamic>;
    return [for (final r in data['releases'] as List) Release(r as Map<String, dynamic>)];
  }

  final _icons = <String, Uint8List>{};
  final _loadingIcons = <String, Future<Uint8List?>>{};

  Uint8List? knownIcon(Release r) => _icons[r.sha256];

  /// The app's icon as a square PNG, or null. Asks again next time if there was none.
  Future<Uint8List?> icon(Release r) => _loadingIcons[r.sha256] ??= () async {
    try {
      final icon = await _channel.invokeMethod<Uint8List>('icon', {'release': jsonEncode(r.json)});
      if (icon != null) _icons[r.sha256] = icon;
      return icon;
    } on PlatformException {
      return null; // offline: a letter does for now
    } finally {
      _loadingIcons.remove(r.sha256)?.ignore();
    }
  }();

  /// Opens Android's share sheet with the APK file. Downloads it first if the phone does not have it.
  Future<String?> share(Release r) async {
    try {
      await _channel.invokeMethod<Object?>('share', {'release': jsonEncode(r.json)});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Something went wrong.';
    }
  }

  Future<String?> open(Release r) => _do('open', {'package': r.packageName});
  Future<String?> uninstall(Release r) => _do('uninstall', {'package': r.packageName});
  Future<String?> allowInstalls() => _do('allowInstalls');
  Future<String?> allowNotifications() => _do('allowNotifications');

  Future<String?> browse(String url) => _do('browse', {'url': url});

  void openPairLink(Uri link) {
    pairLink = link;
    notifyListeners();
  }

  void dismissPairLink() {
    pairLink = null;
    notifyListeners();
  }

  /// Also drops the code on screen, so the same server does not ask again.
  Future<void> declinePairLink() async {
    await _do('declineOffer');
    dismissPairLink();
  }
}

/// Accepts both the app link (appdrop://pair?...) and the web link behind the QR code.
({String server, String code})? parsePairLink(Uri? link) {
  if (link == null) return null;
  final String server;
  final String code;
  if (link.scheme == 'appdrop' && link.host == 'pair') {
    server = link.queryParameters['server'] ?? '';
    code = link.queryParameters['code'] ?? '';
  } else if (link.path.endsWith('/pair')) {
    server = link.replace(path: link.path.substring(0, link.path.length - 5)).removeFragment().toString();
    code = link.fragment;
  } else {
    return null;
  }
  final uri = Uri.tryParse(server);
  final secure = uri != null && (uri.scheme == 'https' || (!kReleaseMode && uri.scheme == 'http'));
  if (!secure || uri.host.isEmpty || uri.userInfo.isNotEmpty || code.isEmpty) return null;
  return (server: server, code: code);
}
