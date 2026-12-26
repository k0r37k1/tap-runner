import 'package:cupertino_ui/cupertino_ui.dart';

import 'driver.dart';
import 'main.dart';

class RunPage extends StatefulWidget {
  const RunPage(this.driver, {super.key});
  final Driver driver;

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on DriverException catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.driver,
    builder: (context, _) {
      final run = widget.driver.run;
      final active = (run?.active ?? false) && widget.driver.connected != false;
      return PopScope(
        canPop: !active,
        child: CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            automaticallyImplyLeading: false,
            middle: Text(switch (run?.status) {
              _ when widget.driver.connected == false => 'Keine Verbindung',
              'running' => 'Läuft',
              'done' => 'Fertig',
              'stopped' => 'Gestoppt',
              _ => 'Fehlgeschlagen',
            }),
            trailing: active
                ? null
                : CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Schließen'),
                  ),
          ),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (run != null) ...[
                        Text(run.title, style: CupertinoTheme.of(context).textTheme.navTitleTextStyle),
                        if (run.result case final result?)
                          Padding(padding: const EdgeInsets.only(top: 12), child: Text(result)),
                        const SizedBox(height: 16),
                        for (final line in run.log.reversed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(line, style: _small(context)),
                          ),
                      ],
                    ],
                  ),
                ),
                if (active) _stopButton(),
              ],
            ),
          ),
        ),
      );
    },
  );

  TextStyle _small(BuildContext context) =>
      TextStyle(fontSize: 15, color: CupertinoColors.secondaryLabel.resolveFrom(context));

  Widget _stopButton() => CupertinoButton(
    onPressed: () => _try(widget.driver.stop),
    child: const Text('Stoppen', style: TextStyle(color: CupertinoColors.destructiveRed)),
  );
}
