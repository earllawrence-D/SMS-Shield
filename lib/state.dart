import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'engine.dart';

class Msg {
  final int id, t;
  final String from, text;
  final Inference res;

  /// True once the user has undone a block on this message, so it can be blocked again from the inbox.
  bool restored = false;
  Msg(this.id, this.from, this.text, this.t) : res = infer(text);
}

/// Bridge to Kotlin for SMS inbox access and incoming messages.
class Native {
  static const _c = MethodChannel('shieldsms/native');
  static Future<T?> call<T>(String m, [dynamic a]) async {
    try {
      return await _c.invokeMethod<T>(m, a);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static void onSms(Future<void> Function() h) =>
      _c.setMethodCallHandler((c) async {
        if (c.method == 'smsArrived') await h();
      });
}

class AppState extends ChangeNotifier {
  final inbox = <Msg>[], blocked = <Msg>[];
  int thr = 2, _id = 0;
  bool smsOk = false;
  String? _toast;
  late SharedPreferences _p;

  int get nowMs => DateTime.now().millisecondsSinceEpoch;
  String? takeToast() {
    final t = _toast;
    _toast = null;
    return t;
  }

  void _say(String m) {
    _toast = m;
  }

  List<Msg> get all =>
      [...inbox, ...blocked]..sort((a, b) => b.t.compareTo(a.t));

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    thr = _p.getInt('thr') ?? 2;
    final raw = _p.getString('msgs');
    if (raw != null) {
      for (final o in jsonDecode(raw) as List) {
        final m = Msg(o['id'], o['from'], o['text'], o['t'])
          ..restored = o['r'] == true;
        _id = _id < m.id ? m.id : _id;
        (o['b'] == true ? blocked : inbox).add(m);
      }
    }
    Native.onSms(drainSms);
    await refreshPerms();
    await drainSms();
  }

  /// Fig 3.10: receive -> separate sender/content -> lazy fuzzy inference -> compare with blocking threshold.
  void receive(String from, String text, {int? t, bool quiet = false}) {
    final receivedAt = t ?? nowMs;
    // Refreshes read the provider's full inbox; avoid re-adding the same stored SMS.
    if ([...inbox, ...blocked].any((m) =>
        m.from == from && m.text == text && m.t == receivedAt)) return;
    final m = Msg(++_id, from, text, receivedAt), isBlocked = m.res.cls >= thr;
    (isBlocked ? blocked : inbox).add(m);
    inbox.sort((a, b) => b.t.compareTo(a.t));
    blocked.sort((a, b) => b.t.compareTo(a.t));
    if (!quiet)
      _say(isBlocked
          ? 'Blocked: ${riskNames[m.res.cls]} (${m.res.score.toStringAsFixed(2)})'
          : 'Delivered to inbox: ${riskNames[m.res.cls]}');
    _save();
    notifyListeners();
  }

  void undo(Msg m) {
    if (blocked.remove(m)) {
      m.restored = true;
      inbox.add(m);
      inbox.sort((a, b) => b.t.compareTo(a.t));
      _say('Message restored to inbox');
      _save();
      notifyListeners();
    }
  }

  /// After undoing a block the message shows in Messages; the user can review it and block it again.
  void reblock(Msg m) {
    if (inbox.remove(m)) {
      m.restored = false;
      blocked.add(m);
      blocked.sort((a, b) => b.t.compareTo(a.t));
      _say('Message blocked again');
      _save();
      notifyListeners();
    }
  }

  /// Inbox messages the filter would have blocked (restored ones, including older saved data) can be blocked again.
  bool canReblock(Msg m) => inbox.contains(m);

  Future<void> drainSms() async {
    final raw = await Native.call<String>('drainSms');
    if (raw == null) return;
    for (final o in jsonDecode(raw) as List) {
      receive(o['from'], o['text'], t: (o['t'] as num).toInt());
    }
  }

  void setThr(int v) {
    thr = v;
    _p.setInt('thr', v);
    notifyListeners();
  }

  Future<void> refreshPerms() async {
    try {
      smsOk = await Permission.sms.isGranted;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> askSms() async {
    try {
      await Permission.sms.request();
    } catch (_) {}
    await refreshPerms();
    if (smsOk) await drainSms();
  }

  /// Asks for SMS access once, on first launch. Settings stays available if the user declines.
  Future<void> askFirstRun() async {
    if (_p.getBool('asked') ?? false) return;
    await _p.setBool('asked', true);
    if (!smsOk) await askSms();
  }

  Future<void> reset() async {
    await _p.clear();
    inbox.clear();
    blocked.clear();
    _id = 0;
    thr = 2;
    notifyListeners();
  }

  void _save() => _p.setString(
      'msgs',
      jsonEncode([
        ...inbox.map((m) => {
              'id': m.id,
              'from': m.from,
              'text': m.text,
              't': m.t,
              'b': false,
              'r': m.restored
            }),
        ...blocked.map((m) => {
              'id': m.id,
              'from': m.from,
              'text': m.text,
              't': m.t,
              'b': true,
              'r': false
            }),
      ]));
}

final app = AppState();
