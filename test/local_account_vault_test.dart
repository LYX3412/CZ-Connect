import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:newclass/core/accounts/campus_accounts.dart';
import 'package:newclass/core/storage/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

class _FlakyVaultStore extends FakeCredentialStore {
  bool failLoginWrites = false;

  @override
  Future<void> saveCampusLogin(CampusAccountSystem system, String value) async {
    if (failLoginWrites) throw StateError('storage unavailable');
    await super.saveCampusLogin(system, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(SettingsStore, SharedPreferences)> loadStore(
    FakeCredentialStore credentials,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SettingsStore(prefs, credentials);
    await store.load();
    return (store, prefs);
  }

  test('portals cover the official services and the local vault systems', () {
    expect(CampusPortal.values.map((portal) => portal.url), [
      'https://jwxt.chzc.edu.cn/cas/login.action',
      'https://ekta.chzc.edu.cn/#/',
      'https://cwc.chzc.edu.cn/appjf/#/',
      'https://my.chzc.edu.cn/wui/index.html#/main/portal/portal-18-1000012?menuIds=-450,-450&_key=zmfd27',
      'https://czwy.chzc.edu.cn/#/',
    ]);
    expect(CampusPortal.academic.accountSystem, isNull);
    expect(CampusAccountSystem.values, [
      CampusAccountSystem.secondClassroom,
      CampusAccountSystem.finance,
      CampusAccountSystem.campusService,
    ]);
  });

  test(
    'local account vault starts empty and stays separate from academic login',
    () async {
      final credentials = FakeCredentialStore()
        ..account = 'timetable-account'
        ..password = 'timetable-password'
        ..cookies = 'session';
      final (store, _) = await loadStore(credentials);

      for (final system in CampusAccountSystem.values) {
        expect(store.campusAccountFor(system), const CampusAccount());
      }
      expect(store.account, 'timetable-account');
      expect(store.password, 'timetable-password');
      expect(store.revision, 0);
      expect(credentials.cookies, 'session');
    },
  );

  test('each extra service saves, reloads and prefills its own account and password', () async {
    final credentials = FakeCredentialStore();
    final (store, prefs) = await loadStore(credentials);
    var notifications = 0;
    store.addListener(() => notifications++);

    await store.saveCampusAccount(
      CampusAccountSystem.secondClassroom,
      account: '  20260002  ',
      password: '',
    );
    await store.saveCampusAccount(
      CampusAccountSystem.finance,
      account: '20260003',
      password: r'p@ss"word\123',
    );

    expect(notifications, 2);
    expect(
      store.campusAccountFor(CampusAccountSystem.secondClassroom),
      const CampusAccount(account: '20260002'),
    );
    expect(
      store.campusAccountFor(CampusAccountSystem.finance).password,
      r'p@ss"word\123',
    );
    expect(
      jsonDecode(
        credentials.campusLogins[CampusAccountSystem.secondClassroom]!,
      ),
      {'account': '20260002', 'password': ''},
    );

    // Storing login hints must not change the timetable session or setup.
    expect(store.account, '');
    expect(store.password, '');
    expect(store.revision, 0);
    expect(credentials.account, isNull);
    expect(credentials.password, isNull);
    expect(credentials.cookies, isNull);
    expect(credentials.campusLogins, hasLength(2));

    final restored = SettingsStore(prefs, credentials);
    await restored.load();
    for (final system in CampusAccountSystem.values) {
      expect(
        restored.campusAccountFor(system),
        store.campusAccountFor(system),
        reason: '${system.title} must be restored before its login page opens',
      );
    }

    final beforeNoop = notifications;
    await restored.saveCampusAccount(
      CampusAccountSystem.secondClassroom,
      account: '20260002',
      password: '',
    );
    expect(notifications, beforeNoop);
  });

  test('empty account is rejected without writing or notifying', () async {
    final credentials = FakeCredentialStore();
    final (store, _) = await loadStore(credentials);
    var notifications = 0;
    store.addListener(() => notifications++);

    await expectLater(
      store.saveCampusAccount(
        CampusAccountSystem.finance,
        account: '   ',
        password: 'secret',
      ),
      throwsArgumentError,
    );
    expect(notifications, 0);
    expect(store.campusAccountFor(CampusAccountSystem.finance).isEmpty, isTrue);
    expect(credentials.campusLogins, isEmpty);
  });

  test(
    'clearing one service keeps the other vault entry and academic login',
    () async {
      final credentials = FakeCredentialStore();
      final (store, _) = await loadStore(credentials);
      await store.saveSetup(
        account: 'timetable-account',
        password: 'timetable-password',
        roomNo: '2620',
      );
      await store.saveCampusAccount(
        CampusAccountSystem.secondClassroom,
        account: '20260002',
        password: 'second-password',
      );
      await store.saveCampusAccount(
        CampusAccountSystem.finance,
        account: '20260003',
        password: 'finance-password',
      );

      await store.clearCampusAccount(CampusAccountSystem.secondClassroom);
      expect(
        store.campusAccountFor(CampusAccountSystem.secondClassroom).isEmpty,
        isTrue,
      );
      expect(
        credentials.campusLogins.containsKey(
          CampusAccountSystem.secondClassroom,
        ),
        isFalse,
      );
      expect(
        store.campusAccountFor(CampusAccountSystem.finance),
        const CampusAccount(account: '20260003', password: 'finance-password'),
      );
      expect(store.account, 'timetable-account');
      expect(store.password, 'timetable-password');
      expect(store.isConfigured, isTrue);

      // Signing out clears both the canonical login and every local vault copy.
      await credentials.clear();
      expect(credentials.campusLogins, isEmpty);
      expect(credentials.account, isNull);
      expect(credentials.password, isNull);
      expect(credentials.cookies, isNull);
    },
  );

  test('failed vault write keeps previous value and does not notify', () async {
    final credentials = _FlakyVaultStore();
    final (store, _) = await loadStore(credentials);
    await store.saveCampusAccount(
      CampusAccountSystem.finance,
      account: 'old-account',
      password: 'old-password',
    );
    var notifications = 0;
    store.addListener(() => notifications++);

    credentials.failLoginWrites = true;
    await expectLater(
      store.saveCampusAccount(
        CampusAccountSystem.finance,
        account: 'new-account',
        password: 'new-password',
      ),
      throwsStateError,
    );
    expect(notifications, 0);
    expect(
      store.campusAccountFor(CampusAccountSystem.finance),
      const CampusAccount(account: 'old-account', password: 'old-password'),
    );
    expect(jsonDecode(credentials.campusLogins[CampusAccountSystem.finance]!), {
      'account': 'old-account',
      'password': 'old-password',
    });
  });

  test(
    'malformed vault data is ignored without losing the other service',
    () async {
      final credentials = FakeCredentialStore();
      final (store, prefs) = await loadStore(credentials);
      await store.saveCampusAccount(
        CampusAccountSystem.finance,
        account: '20260003',
        password: 'finance-password',
      );
      credentials.campusLogins[CampusAccountSystem.secondClassroom] =
          'not-json';
      final restored = SettingsStore(prefs, credentials);
      await restored.load();
      expect(
        restored.campusAccountFor(CampusAccountSystem.finance),
        const CampusAccount(account: '20260003', password: 'finance-password'),
      );
      expect(
        restored.campusAccountFor(CampusAccountSystem.secondClassroom).isEmpty,
        isTrue,
      );
    },
  );

  test('campus tool switches default off and persist independently', () async {
    final credentials = FakeCredentialStore();
    final (store, prefs) = await loadStore(credentials);
    expect(store.showCampusClassrooms, isFalse);
    expect(store.showCampusMap, isFalse);

    await store.updateCampusTools(showClassrooms: true);
    expect(store.showCampusClassrooms, isTrue);
    expect(store.showCampusMap, isFalse);
    var notifications = 0;
    store.addListener(() => notifications++);
    await store.updateCampusTools(showClassrooms: true);
    expect(notifications, 0);

    final restored = SettingsStore(prefs, credentials);
    await restored.load();
    expect(restored.showCampusClassrooms, isTrue);
    expect(restored.showCampusMap, isFalse);
    await restored.updateCampusTools(showClassrooms: false, showMap: true);
    expect(restored.showCampusClassrooms, isFalse);
    expect(restored.showCampusMap, isTrue);
  });

  test('takeout locker remembers a four-digit tail locally', () async {
    final credentials = FakeCredentialStore();
    final (store, prefs) = await loadStore(credentials);
    expect(store.takeoutLockerTail, isEmpty);
    expect(store.takeoutLockerSite, '5号楼外卖柜');

    await expectLater(
      store.updateTakeoutLocker(tail: '12a4', site: '西门外卖柜'),
      throwsFormatException,
    );
    expect(store.takeoutLockerTail, isEmpty);

    await store.updateTakeoutLocker(tail: '2588', site: '西门外卖柜');
    expect(store.takeoutLockerTail, '2588');
    expect(store.takeoutLockerSite, '西门外卖柜');

    final restored = SettingsStore(prefs, credentials);
    await restored.load();
    expect(restored.takeoutLockerTail, '2588');
    expect(restored.takeoutLockerSite, '西门外卖柜');
    expect(credentials.campusLogins, isEmpty);

    await restored.updateTakeoutLocker(tail: '', site: '西门外卖柜');
    expect(restored.takeoutLockerTail, isEmpty);
  });
}
