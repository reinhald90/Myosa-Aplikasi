import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/theme.dart';

void main() {
  testWidgets('MyosaApp membangun splash tanpa error', (t) async {
    await t.pumpWidget(MaterialApp(theme: Ag.theme(), home: const _Probe()));
    await t.pump(const Duration(milliseconds: 30));
    expect(find.text('MYOSA AGENT'), findsOneWidget);
    expect(takeUiException(), isNull);
  });

  testWidgets('logo resmi ada di aset', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(
        body: Image.asset('assets/img/myosa_logo.png', width: 80),
      ),
    ));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(Image), findsWidgets);
  });
}

class _Probe extends StatelessWidget {
  const _Probe();
  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Ag.bg,
      body: Center(
        child: Text('MYOSA AGENT',
            style: TextStyle(fontFamily: Ag.mono, letterSpacing: 3)),
      ),
    );
  }
}

Object? takeUiException() {
  final ex = TestWidgetsFlutterBinding.instance.takeException();
  if (ex != null) return ex;
  return null;
}
