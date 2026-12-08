import 'dart:js_interop';

@JS('openfoodAlerts.playBeep')
external JSBoolean _jsPlayBeep(
  JSNumber volume,
  JSNumber durationSec,
  JSBoolean isNewOrder,
);

@JS('openfoodAlerts.unlockAudio')
external void _jsUnlockAudio();

@JS('openfoodAlerts.getNotificationPermission')
external JSString _jsGetNotificationPermission();

@JS('openfoodAlerts.requestNotificationPermission')
external JSPromise<JSString> _jsRequestNotificationPermission();

@JS('openfoodAlerts.showNotification')
external JSBoolean _jsShowNotification(
  JSString title,
  JSString body,
  JSString tag,
);

@JS('openfoodAlerts.getStorage')
external JSString? _jsGetStorage(JSString key);

@JS('openfoodAlerts.setStorage')
external void _jsSetStorage(JSString key, JSString value);

@JS('openfoodAlerts.openUrl')
external JSBoolean _jsOpenUrl(JSString url);

bool playWebBeep({
  required double volume,
  required double durationSec,
  required bool isNewOrder,
}) {
  try {
    return _jsPlayBeep(volume.toJS, durationSec.toJS, isNewOrder.toJS).toDart;
  } catch (_) {
    return false;
  }
}

void unlockWebAudio() {
  try {
    _jsUnlockAudio();
  } catch (_) {}
}

String getWebNotificationPermission() {
  try {
    return _jsGetNotificationPermission().toDart;
  } catch (_) {
    return 'unsupported';
  }
}

Future<String> requestWebNotificationPermission() async {
  try {
    final res = await _jsRequestNotificationPermission().toDart;
    return res.toDart;
  } catch (_) {
    return 'denied';
  }
}

bool showWebBrowserNotification({
  required String title,
  required String body,
  required String tag,
}) {
  try {
    return _jsShowNotification(title.toJS, body.toJS, tag.toJS).toDart;
  } catch (_) {
    return false;
  }
}

String? readWebStorage(String key) {
  try {
    return _jsGetStorage(key.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

void writeWebStorage(String key, String value) {
  try {
    _jsSetStorage(key.toJS, value.toJS);
  } catch (_) {}
}

bool openExternalWebUrl(String url) {
  try {
    return _jsOpenUrl(url.toJS).toDart;
  } catch (_) {
    return false;
  }
}
