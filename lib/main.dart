import 'package:cupertino_ui/cupertino_ui.dart';

import 'driver.dart';
import 'flows_page.dart';
import 'run_page.dart';

/// Started by the driver with [token, documents folder].
void main(List<String> args) => runApp(TapRunnerApp(Driver(args[0]), documents: args[1]));

class TapRunnerApp extends StatelessWidget {
  const TapRunnerApp(this.driver, {required this.documents, super.key});
  final Driver driver;
  final String documents;

  @override
  Widget build(BuildContext context) => CupertinoApp(
    title: 'Tap Runner',
    localizationsDelegates: const [GlobalCupertinoLocalizations.delegate],
    supportedLocales: const [Locale('de'), Locale('en')],
    theme: const CupertinoThemeData(
      primaryColor: CupertinoDynamicColor.withBrightness(color: Color(0xFF0B6B60), darkColor: Color(0xFFFFC94A)),
      primaryContrastingColor: CupertinoDynamicColor.withBrightness(
        color: Color(0xFFFFFFFF),
        darkColor: Color(0xFF0B3B36),
      ),
    ),
    home: Home(driver, documents: documents),
  );
}

class Home extends StatefulWidget {
  const Home(this.driver, {required this.documents, super.key});
  final Driver driver;
  final String documents;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  bool _runOpen = false;

  @override
  void initState() {
    super.initState();
    widget.driver.addListener(_openActiveRun);
    widget.driver.startPolling();
  }

  @override
  void dispose() {
    widget.driver.removeListener(_openActiveRun);
    super.dispose();
  }

  Future<void> _openActiveRun() async {
    if (_runOpen || !(widget.driver.run?.active ?? false)) return;
    _runOpen = true;
    await Navigator.of(context)
        .push(CupertinoPageRoute<void>(fullscreenDialog: true, builder: (_) => RunPage(widget.driver)));
    _runOpen = false;
  }

  @override
  Widget build(BuildContext context) => FlowsPage(widget.driver, documents: widget.documents);
}

Future<void> showError(BuildContext context, Object error) => showCupertinoDialog<void>(
  context: context,
  builder: (context) => CupertinoAlertDialog(
    title: const Text('Das hat nicht geklappt'),
    content: Text(error is FormatException ? error.message : '$error'),
    actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
  ),
);
