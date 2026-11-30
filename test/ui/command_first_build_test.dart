import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/ui/commands.dart';

/// runApp builds outside a frame (it attaches the tree with the
/// scheduler idle, at launch and when the studio is swapped): a widget that registers a command in its
/// initState there must not mark the command scope dirty mid-build. The
/// command palette does exactly that at launch.
void main() {
  testWidgets('a command registered while runApp builds is told after it', (
    tester,
  ) async {
    final registry = CommandRegistry();
    addTearDown(registry.dispose);
    var told = 0;
    registry.addListener(() => told++);
    var shown = false;
    late StateSetter set;
    await tester.pumpWidget(
      CommandScope(
        registry: registry,
        child: StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return shown ? _Registers(registry) : const SizedBox();
          },
        ),
      ),
    );
    // As runApp does: build at once, outside a frame, the scheduler idle.
    set(() => shown = true);
    final binding = tester.binding;
    expect(binding.schedulerPhase, SchedulerPhase.idle);
    binding.buildOwner!.buildScope(binding.rootElement!);
    expect(tester.takeException(), isNull);
    expect(registry['x'], isNotNull);
    await tester.pump();
    expect(told, 1);
  });
}

/// Registers in initState, with the registry handed over, as the
/// command palette's host does.
class _Registers extends StatefulWidget {
  const _Registers(this.registry);

  final CommandRegistry registry;

  @override
  State<_Registers> createState() => _RegistersState();
}

class _RegistersState extends State<_Registers> {
  late final VoidCallback _remove;

  @override
  void initState() {
    super.initState();
    _remove = widget.registry.register(
      StudioCommand(id: 'x', label: 'X', run: () {}),
    );
  }

  @override
  void dispose() {
    _remove();
    super.dispose();
  }

  // Depends on the scope, as the shell's widgets do: the scope marks it
  // dirty when the registry changes.
  @override
  Widget build(BuildContext context) {
    CommandScope.of(context);
    return const SizedBox();
  }
}
