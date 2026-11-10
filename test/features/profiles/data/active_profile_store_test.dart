import 'package:flutter_test/flutter_test.dart';
import 'package:media_fast_view/features/profiles/data/active_profile_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads null when nothing was ever stored', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const store = ActiveProfileStore();

    expect(await store.read(), isNull);
  });

  test('returns what write stored, even on another instance', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const writer = ActiveProfileStore();
    const reader = ActiveProfileStore();

    await writer.write('p-1');

    expect(await reader.read(), 'p-1');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('active_profile_id'), 'p-1');
  });

  test('maps an empty stored string to null', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'active_profile_id': '',
    });
    const store = ActiveProfileStore();

    expect(await store.read(), isNull);
  });

  test('overwrite replaces the previous id', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const store = ActiveProfileStore();

    await store.write('p-first');
    await store.write('p-second');

    expect(await store.read(), 'p-second');
    expect(await const ActiveProfileStore().read(), 'p-second');
  });

  test('a mock reset isolates later reads from earlier writes', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const store = ActiveProfileStore();
    await store.write('p-1');
    expect(await store.read(), 'p-1');

    SharedPreferences.setMockInitialValues(<String, Object>{});

    expect(await const ActiveProfileStore().read(), isNull);
  });
}
