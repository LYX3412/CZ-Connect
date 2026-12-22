import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/accounts/campus_accounts.dart';

Future<void> openCampusLogin(
  BuildContext context, {
  required CampusPortal portal,
  String account = '',
  String password = '',
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        CampusLoginPage(portal: portal, account: account, password: password),
  ),
);

/// An in-app browser used only for campus sign-in pages. The native Android
/// view fills the visible login form once, without submitting it or handling
/// payment confirmation. Credentials never enter the page URL.
class CampusLoginPage extends StatelessWidget {
  const CampusLoginPage({
    super.key,
    required this.portal,
    required this.account,
    required this.password,
  });

  final CampusPortal portal;
  final String account;
  final String password;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(portal.title)),
      body: PortalWebView(portal: portal, account: account, password: password),
    );
  }
}

/// Android embeds the official site and fills the saved account without
/// submitting any payment; other targets keep a readable explanation.
class PortalWebView extends StatelessWidget {
  const PortalWebView({
    super.key,
    required this.portal,
    required this.account,
    required this.password,
  });

  final CampusPortal portal;
  final String account;
  final String password;

  @override
  Widget build(BuildContext context) {
    return defaultTargetPlatform == TargetPlatform.android && !kIsWeb
        ? AndroidView(
            viewType: 'newclass/campus-login-webview',
            layoutDirection: TextDirection.ltr,
            creationParams: <String, Object?>{
              'url': portal.url,
              'account': account,
              'password': password,
            },
            creationParamsCodec: const StandardMessageCodec(),
          )
        : _Unavailable(portal: portal);
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.portal});

  final CampusPortal portal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.public_rounded,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 14),
            Text('${portal.title}网页登录', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '当前平台暂不支持应用内自动填充。Android 版可在应用内打开并预填本地保存的账号和密码。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SelectableText(portal.url, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
