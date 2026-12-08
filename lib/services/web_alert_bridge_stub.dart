bool playWebBeep({
  required double volume,
  required double durationSec,
  required bool isNewOrder,
}) =>
    false;

void unlockWebAudio() {}

String getWebNotificationPermission() => 'unsupported';

Future<String> requestWebNotificationPermission() async => 'unsupported';

bool showWebBrowserNotification({
  required String title,
  required String body,
  required String tag,
}) =>
    false;

String? readWebStorage(String key) => null;

void writeWebStorage(String key, String value) {}

bool openExternalWebUrl(String url) => false;
