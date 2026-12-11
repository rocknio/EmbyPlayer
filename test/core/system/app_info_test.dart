import 'package:embyplayer/core/system/app_info.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('embyplayer/system');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('版本号是问系统要的', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'getVersionName' ? '9.9.9' : null,
        );

    expect(await AppInfo.versionName(), '9.9.9');
  });

  test('系统不答（测试、桌面）时给 null，不抛错', () async {
    expect(await AppInfo.versionName(), isNull);
  });
}
