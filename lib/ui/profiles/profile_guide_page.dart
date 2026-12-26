import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/domain/flow_guide.dart';
import 'package:holybeans/domain/pressure_trace.dart';
import 'package:holybeans/domain/profile_sync.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_pressure_session.dart';
import 'package:holybeans/ui/brews/brew_scale_session.dart';
import 'package:holybeans/ui/brews/brew_timer.dart';
import 'package:holybeans/ui/brews/pressure_assistant/pressure_readouts.dart';
import 'package:holybeans/ui/brews/pressure_assistant/shot_guide_chart.dart';
import 'package:holybeans/ui/profiles/profile_guide_chart.dart';
import 'package:holybeans/ui/profiles/profile_guide_summary.dart';
import 'package:intl/intl.dart';

class ProfileGuidePage extends StatefulWidget {
  const ProfileGuidePage({
    super.key,
    required this.profile,
    required this.timer,
    this.scale,
    this.pressure,
  });
  final ExtractionProfile profile;
  final BrewTimer timer;
  final BrewScaleSession? scale;
  final BrewPressureSession? pressure;
  @override
  State<ProfileGuidePage> createState() => _ProfileGuidePageState();
}

class _ProfileGuidePageState extends State<ProfileGuidePage> {
  final tick = Stopwatch();
  final updates = ValueNotifier(0);
  Timer? refresh;
  Timer? stale;
  StreamSubscription<double>? subscription;
  double? pressure;
  late ProfileSync sync = ProfileSync(widget.profile);
  bool combined = true;
  final controls = ValueNotifier((running: false, canStart: true));
  int get elapsed =>
      widget.timer.elapsedSeconds * 1000 +
      tick.elapsedMilliseconds.clamp(0, 999);
  void changed() {
    controls.value = (
      running: widget.timer.running,
      canStart: widget.timer.canStart,
    );
    updates.value++;
  }

  void clockChanged() {
    if (!widget.timer.running &&
        widget.timer.minutes.text.isEmpty &&
        widget.timer.seconds.text.isEmpty) {
      sync = ProfileSync(widget.profile);
    }
    tick
      ..reset()
      ..stop();
    if (widget.timer.running) {
      tick.start();
      refresh ??= Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => changed(),
      );
    } else {
      refresh?.cancel();
      refresh = null;
    }
    changed();
  }

  void connectionChanged() {
    if (!(widget.pressure?.sensor.connected ?? false)) pressure = null;
    changed();
  }

  @override
  void initState() {
    super.initState();
    widget.timer.addListener(clockChanged);
    widget.scale?.addListener(changed);
    widget.scale?.scale.addListener(changed);
    widget.pressure?.sensor.addListener(connectionChanged);
    subscription = widget.pressure?.sensor.readings.listen((bar) {
      stale?.cancel();
      pressure = bar.isFinite && bar >= 0 && bar <= 30 ? bar : null;
      changed();
      stale = Timer(PressureTrace.staleAfter, () {
        pressure = null;
        changed();
      });
    });
    clockChanged();
  }

  @override
  void dispose() {
    widget.timer.removeListener(clockChanged);
    widget.scale?.removeListener(changed);
    widget.scale?.scale.removeListener(changed);
    widget.pressure?.sensor.removeListener(connectionChanged);
    refresh?.cancel();
    stale?.cancel();
    unawaited(subscription?.cancel());
    controls.dispose();
    updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final p = widget.profile;
    final notes = p.notesFor(Localizations.localeOf(context).languageCode);
    final both = p.flow.isNotEmpty && p.pressure.isNotEmpty;

    final instructions = <Widget>[
      ExpansionTile(
        title: Text(s.shotAssistant),
        children: [Text(s.profileManual), Text(s.profileClock)],
      ),
      if (notes.trim().isNotEmpty)
        ExpansionTile(
          title: Text(s.profileInstructions),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.symmetric(vertical: 12),
          children: [Text(notes)],
        ),
      const SizedBox(height: 12),
    ];
    final selector = both
        ? SegmentedButton<bool>(
            key: const ValueKey('profile-guide-mode'),
            segments: [
              ButtonSegment(
                value: true,
                label: Text(s.profileCombined),
                icon: const Icon(Icons.show_chart),
              ),
              ButtonSegment(
                value: false,
                label: Text(s.profileSeparate),
                icon: const Icon(Icons.view_agenda_outlined),
              ),
            ],
            selected: {combined},
            onSelectionChanged: (value) =>
                setState(() => combined = value.single),
          )
        : null;
    final n = NumberFormat('0.0', Localizations.localeOf(context).toString());
    String value(double? v) => v == null ? '—' : n.format(v);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) widget.timer.stop(completed: false);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(p.name)),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ListenableBuilder(
              listenable: updates,
              child: ValueListenableBuilder(
                valueListenable: controls,
                builder: (context, state, _) => Wrap(
                  spacing: 12,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('profile-guide-toggle'),
                      onPressed: state.running || state.canStart
                          ? widget.timer.toggle
                          : null,
                      icon: Icon(state.running ? Icons.stop : Icons.play_arrow),
                      label: Text(state.running ? s.stopTimer : s.startTimer),
                    ),
                    if (!state.running)
                      IconButton.outlined(
                        onPressed: widget.timer.reset,
                        tooltip: s.resetTimer,
                        icon: const Icon(Icons.restart_alt),
                      ),
                  ],
                ),
              ),
              builder: (context, buttons) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${n.format(elapsed / 1000)} s',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  if (p.predictedGrams != null || p.targetGrams != null)
                    Text(
                      '${value(widget.scale?.guideWeightGrams)} / ${value(p.predictedGrams ?? p.targetGrams)} g',
                    ),
                  buttons!,
                ],
              ),
            ),
          ),
        ),
        body: ListenableBuilder(
          listenable: updates,
          builder: (context, _) {
            final frameMs = elapsed;
            final bars =
                widget.pressure?.trace.guidePoints ?? const <GuidePoint>[];
            final flow = widget.scale?.flowTrace.points ?? const <GuidePoint>[];
            if (widget.timer.running) {
              sync.observe(
                pressureConnected: widget.pressure?.sensor.connected == true,
                pressure: bars,
                flow: widget.scale?.scale.connected == true ? flow : const [],
              );
            }
            final guideMs = frameMs - sync.offsetMs;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...instructions,
                  if (sync.event case final event?)
                    Text(
                      'Smart Sync · ${event == ProfileSyncEvent.pressure ? s.curvePressure : s.curveFlow} · ${sync.offsetMs >= 0 ? "+" : ""}${n.format(sync.offsetMs / 1000)} s',
                    ),
                  if (guideMs > p.durationMs) Text(s.pressureGuideComplete),
                  if (both) ...[
                    selector!,
                    const SizedBox(height: 12),
                    if (combined) ...[
                      ProfileGuideSummary(
                        profile: p,
                        elapsedMs: guideMs,
                        flowActual: widget.timer.running
                            ? widget.scale?.flowGramsPerSecond
                            : null,
                        pressureActual: widget.timer.running ? pressure : null,
                      ),
                      const SizedBox(height: 8),
                      ProfileGuideChart(
                        profile: p,
                        elapsedMs: frameMs,
                        referenceOffsetMs: sync.offsetMs,
                        flowTrace: flow,
                        pressureTrace: bars,
                        flowActual: widget.timer.running
                            ? widget.scale?.flowGramsPerSecond
                            : null,
                        pressureActual: widget.timer.running ? pressure : null,
                      ),
                      Text(
                        s.profileGuideLegend,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  for (final channel in [
                    p.primary,
                    p.primary == 'flow' ? 'pressure' : 'flow',
                  ])
                    if ((!both || !combined) &&
                        (channel == 'flow' ? p.flow : p.pressure)
                            .isNotEmpty) ...[
                      Text(
                        channel == 'flow' ? s.curveFlow : s.curvePressure,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (p.flow.isEmpty || p.pressure.isEmpty)
                        PressureReadouts(
                          target: value(
                            p.targetAt(
                              channel == 'flow' ? p.flow : p.pressure,
                              guideMs,
                            ),
                          ),
                          actual: value(
                            !widget.timer.running
                                ? null
                                : channel == 'flow'
                                ? widget.scale?.flowGramsPerSecond
                                : pressure,
                          ),
                          unit: channel == 'flow' ? 'g/s' : 'bar',
                          keyPrefix: 'profile-$channel',
                          actualLabel: channel == 'flow'
                              ? s.flowGuideActual
                              : null,
                        ),
                      if (p.flow.isNotEmpty && p.pressure.isNotEmpty)
                        Wrap(
                          spacing: 20,
                          runSpacing: 4,
                          children: [
                            Text(
                              '${s.pressureGuideTarget}: ${value(p.targetAt(channel == 'flow' ? p.flow : p.pressure, guideMs))} ${channel == 'flow' ? 'g/s' : 'bar'}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${channel == 'flow' ? s.flowGuideActual : s.pressureGuideActual}: ${value(!widget.timer.running
                                  ? null
                                  : channel == 'flow'
                                  ? widget.scale?.flowGramsPerSecond
                                  : pressure)} ${channel == 'flow' ? 'g/s' : 'bar'}',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                      Text(
                        '${s.pressureGuideAhead}: ${value(p.targetAt(channel == 'flow' ? p.flow : p.pressure, guideMs + 2000))} ${channel == 'flow' ? 'g/s' : 'bar'}',
                      ),
                      if (!both || !combined)
                        ShotGuideChart(
                          height: p.flow.isNotEmpty && p.pressure.isNotEmpty
                              ? 145
                              : 250,
                          reference: shiftedReference(
                            p,
                            channel == 'flow' ? p.flow : p.pressure,
                            sync.offsetMs,
                          ),
                          target: p.targetAt(
                            channel == 'flow' ? p.flow : p.pressure,
                            guideMs,
                          ),
                          elapsedMs: frameMs,
                          actual: !widget.timer.running
                              ? null
                              : channel == 'flow'
                              ? widget.scale?.flowGramsPerSecond
                              : pressure,
                          trace: channel == 'flow' ? flow : bars,
                          unit: channel == 'flow' ? 'g/s' : 'bar',
                        ),
                      if (channel == 'flow' &&
                          widget.scale?.scale.connected != true)
                        Text(s.flowGuideConnect),
                      if (channel == 'flow' &&
                          widget.scale?.scale.connected == true &&
                          widget.timer.running &&
                          widget.scale?.flowGramsPerSecond == null)
                        Text(
                          widget.scale!.hasRecentFlowReading
                              ? s.flowGuideWaiting
                              : s.flowGuideStale,
                        ),
                      if (channel == 'pressure' && pressure == null)
                        Text(s.pressureGuideManual),
                      const SizedBox(height: 16),
                    ],
                  if (both && combined) ...[
                    if (widget.scale?.scale.connected != true)
                      Text(s.flowGuideConnect),
                    if (widget.scale?.scale.connected == true &&
                        widget.timer.running &&
                        widget.scale?.flowGramsPerSecond == null)
                      Text(
                        widget.scale!.hasRecentFlowReading
                            ? s.flowGuideWaiting
                            : s.flowGuideStale,
                      ),
                    if (pressure == null) Text(s.pressureGuideManual),
                  ],
                  if (p.weightAt(guideMs) case final weight?)
                    Text(s.flowGuideExpectedWeight(value(weight))),
                  Text(s.pressureGuideExit),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
