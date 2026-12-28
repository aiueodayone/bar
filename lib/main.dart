import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import 'providers/app_settings_provider.dart';
import 'providers/genre_provider.dart';
import 'providers/memo_provider.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/ad_consent_service.dart';
import 'services/settings_service.dart';
import 'theme/app_theme_data.dart';

void main() {
  // 想定していない箇所で例外が出ても、アプリ全体が落ちるのではなく
  // ログに残すだけに留める安全網。個別の対処(広告SDK・課金APIなど)は
  // それぞれの箇所でも別途 try/catch している。
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (details) {
        FlutterError.presentError(details);
      };

      _registerAdditionalLicenses();

      runApp(const MemoApp());

      // 広告の同意取得(UMP)と広告SDKの初期化はネットワーク状況によっては
      // 数秒〜それ以上かかることがある。ここで await してしまうと、その間
      // ずっとアプリの最初の画面が描画されず(OS側のスプラッシュがぐるぐる
      // 回り続けたように見える)、起動が遅くなる。BannerAdWidget 側は同意が
      // 取れるまで何も表示しない作りになっているので、待たずに裏で進める。
      // 同意画面は OS のダイアログとして最初の画面の上に出るため、
      // runApp の後に呼ぶ。
      unawaited(_initAds());
      unawaited(_removeLeftoverSpeechModel());
    },
    (error, stack) {
      // 未捕捉の例外はここで握りつぶし、アプリを落とさない。
      debugPrint('Uncaught error: $error\n$stack');
    },
  );
}

/// 以前の版にあった文字起こし機能は、音声認識用のデータ(約50MB)を端末に
/// ダウンロードして保存していた。機能を外した今は使い道が無いので、
/// 残っていれば削除して容量を空ける。
Future<void> _removeLeftoverSpeechModel() async {
  try {
    final documents = await getApplicationDocumentsDirectory();
    final models = Directory(p.join(documents.path, 'models'));
    if (await models.exists()) {
      await models.delete(recursive: true);
    }
  } catch (_) {
    // 消せなくてもアプリの動作には影響しない。
  }
}

Future<void> _initAds() async {
  try {
    await AdConsentService.instance.initialize();
  } catch (_) {
    // 広告なしで続行
  }
}

/// 「設定」のライセンス表示は pub パッケージに同梱された LICENSE を自動で
/// 集めるが、フォント(assets/fonts/)はアプリ内蔵のアセットなので対象に
/// ならない。ここで明示的に登録して一覧に出す。
void _registerAdditionalLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['Noto Sans JP'], _notoSansJpOfl);
  });
}

const _notoSansJpOfl = '''
Copyright 2014-2021 Adobe (http://www.adobe.com/), with Reserved Font Name 'Source'

This Font Software is licensed under the SIL Open Font License, Version 1.1.
This license is copied below, and is also available with a FAQ at:
https://scripts.sil.org/OFL


-----------------------------------------------------------
SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007
-----------------------------------------------------------

PREAMBLE
The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font creation
efforts of academic and linguistic communities, and to provide a free and
open framework in which fonts may be shared and improved in partnership
with others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The
fonts, including any derivative works, can be bundled, embedded,
redistributed and/or sold with any software provided that any reserved
names are not used by derivative works. The fonts and derivatives,
however, cannot be released under any other type of license. The
requirement for fonts to remain under this license does not apply
to any document created using the fonts or their derivatives.

DEFINITIONS
"Font Software" refers to the set of files released by the Copyright
Holder(s) under this license and clearly marked as such. This may
include source files, build scripts and documentation.

"Reserved Font Name" refers to any names specified as such after the
copyright statement(s).

"Original Version" refers to the collection of Font Software components as
distributed by the Copyright Holder(s).

"Modified Version" refers to any derivative made by adding to, deleting,
or substituting -- in part or in whole -- any of the components of the
Original Version, by changing formats or by porting the Font Software to a
new environment.

"Author" refers to any designer, engineer, programmer, technical
writer or other person who contributed to the Font Software.

PERMISSION & CONDITIONS
Permission is hereby granted, free of charge, to any person obtaining
a copy of the Font Software, to use, study, copy, merge, embed, modify,
redistribute, and sell modified and unmodified copies of the Font
Software, subject to the following conditions:

1) Neither the Font Software nor any of its individual components,
in Original or Modified Versions, may be sold by itself.

2) Original or Modified Versions of the Font Software may be bundled,
redistributed and/or sold with any software, provided that each copy
contains the above copyright notice and this license. These can be
included either as stand-alone text files, human-readable headers or
in the appropriate machine-readable metadata fields within text or
binary files as long as those fields can be easily viewed by the user.

3) No Modified Version of the Font Software may use the Reserved Font
Name(s) unless explicit written permission is granted by the corresponding
Copyright Holder. This restriction only applies to the primary font name as
presented to the users.

4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font
Software shall not be used to promote, endorse or advertise any
Modified Version, except to acknowledge the contribution(s) of the
Copyright Holder(s) and the Author(s) or with their explicit written
permission.

5) The Font Software, modified or unmodified, in part or in whole,
must be distributed entirely under this license, and must not be
distributed under any other license. The requirement for fonts to
remain under this license does not apply to any document created
using the Font Software.

TERMINATION
This license becomes null and void if any of the above conditions are
not met.

DISCLAIMER
THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE
COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL
DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM
OTHER DEALINGS IN THE FONT SOFTWARE.
''';

class MemoApp extends StatelessWidget {
  const MemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => MemoProvider()
            ..load()
            ..purgeExpiredTrash(),
        ),
        ChangeNotifierProvider(create: (_) => GenreProvider()..load()),
        ChangeNotifierProvider(create: (_) => AppSettingsProvider()..init()),
      ],
      child: Builder(
        builder: (context) {
          final appSettings = context.watch<AppSettingsProvider>();
          return MaterialApp(
            title: '手もとメモ',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ja', 'JP'),
            supportedLocales: const [Locale('ja', 'JP')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            themeMode: appSettings.darkModeEnabled
                ? ThemeMode.dark
                : ThemeMode.light,
            theme: buildAppTheme(Brightness.light),
            darkTheme: buildAppTheme(Brightness.dark),
            home: const _AppEntryPoint(),
          );
        },
      ),
    );
  }
}

/// 初回起動かどうかを判定し、オンボーディングかホーム画面のどちらかを表示する。
class _AppEntryPoint extends StatefulWidget {
  const _AppEntryPoint();

  @override
  State<_AppEntryPoint> createState() => _AppEntryPointState();
}

class _AppEntryPointState extends State<_AppEntryPoint> {
  late final Future<bool> _hasSeenOnboarding = SettingsService()
      .hasSeenOnboarding();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _hasSeenOnboarding,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return snapshot.data! ? const HomeScreen() : const OnboardingScreen();
      },
    );
  }
}
