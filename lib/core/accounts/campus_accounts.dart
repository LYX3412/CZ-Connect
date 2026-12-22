import 'package:flutter/foundation.dart';

/// Extra campus services the user may keep a local, sign-in-ready credential
/// for. The academic service uses the canonical timetable login instead of a
/// second copy here.
enum CampusAccountSystem {
  secondClassroom(id: 'second_classroom', title: '第二课堂', hint: '学号 / 第二课堂账号'),
  finance(id: 'finance', title: '财务缴费', hint: '学号 / 缴费账号'),
  campusService(id: 'campus_service', title: '校园服务', hint: '统一身份认证账号');

  const CampusAccountSystem({
    required this.id,
    required this.title,
    required this.hint,
  });

  /// Stable identifier used for the secure-storage keys.
  final String id;
  final String title;
  final String hint;
}

/// Stable browser entry points used by the in-app sign-in helper.
class CampusPortal {
  const CampusPortal._(this.id, this.title, this.url);

  final String id;
  final String title;
  final String url;

  static const academic = CampusPortal._(
    'academic',
    '教务系统',
    'https://jwxt.chzc.edu.cn/cas/login.action',
  );
  static const secondClassroom = CampusPortal._(
    'second_classroom',
    '第二课堂',
    'https://ekta.chzc.edu.cn/#/',
  );
  static const finance = CampusPortal._(
    'finance',
    '财务缴费',
    'https://cwc.chzc.edu.cn/appjf/#/',
  );
  static const campusService = CampusPortal._(
    'campus_service',
    '校园服务',
    'https://my.chzc.edu.cn/wui/index.html#/main/portal/portal-18-1000012?menuIds=-450,-450&_key=zmfd27',
  );
  static const repair = CampusPortal._(
    'repair',
    '校园报修',
    'https://czwy.chzc.edu.cn/#/',
  );

  static const values = [
    academic,
    secondClassroom,
    finance,
    campusService,
    repair,
  ];

  CampusAccountSystem? get accountSystem => switch (id) {
    'second_classroom' => CampusAccountSystem.secondClassroom,
    'finance' => CampusAccountSystem.finance,
    'campus_service' || 'repair' => CampusAccountSystem.campusService,
    _ => null,
  };
}

@immutable
class CampusAccount {
  const CampusAccount({this.account = '', this.password = ''});

  final String account;
  final String password;

  bool get isEmpty => account.isEmpty && password.isEmpty;
  bool get hasPassword => password.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CampusAccount &&
          other.account == account &&
          other.password == password;

  @override
  int get hashCode => Object.hash(account, password);

  @override
  String toString() => 'CampusAccount(account: $account, password: ***)';
}
