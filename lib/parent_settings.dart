import 'package:flutter/material.dart';

import 'learners.dart';

class PracticePreferences {
  const PracticePreferences({
    this.sound = false,
    this.reduceMotion = false,
    this.autoAdvance = false,
  });
  final bool sound, reduceMotion, autoAdvance;

  factory PracticePreferences.fromJson(Map<String, dynamic> json) =>
      PracticePreferences(
        sound: json['sound'] == true,
        reduceMotion: json['reduceMotion'] == true,
        autoAdvance: json['autoAdvance'] == true,
      );

  Map<String, bool> toJson() => {
    'sound': sound,
    'reduceMotion': reduceMotion,
    'autoAdvance': autoAdvance,
  };

  PracticePreferences copyWith({
    bool? sound,
    bool? reduceMotion,
    bool? autoAdvance,
  }) => PracticePreferences(
    sound: sound ?? this.sound,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    autoAdvance: autoAdvance ?? this.autoAdvance,
  );
}

class AutoAdvanceSwitch extends StatelessWidget {
  const AutoAdvanceSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('Automatically show next question'),
    subtitle: Text(
      value
          ? 'The next question appears after feedback.'
          : 'Tap Next question after feedback.',
    ),
    value: value,
    onChanged: onChanged,
  );
}

class DeviceSettingsPanel extends StatefulWidget {
  const DeviceSettingsPanel({
    super.key,
    required this.load,
    required this.preferences,
    required this.save,
    required this.onChangePin,
  });
  final PracticePreferences Function() preferences;
  final Future<void> Function() load;
  final Future<void> Function(PracticePreferences) save;
  final VoidCallback onChangePin;

  @override
  State<DeviceSettingsPanel> createState() => _DeviceSettingsPanelState();
}

class _DeviceSettingsPanelState extends State<DeviceSettingsPanel> {
  PracticePreferences? optimistic;
  String? saving, failed;
  bool loading = true, loadFailed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      loadFailed = false;
    });
    try {
      await widget.load();
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> update(String row, PracticePreferences next) async {
    if (saving != null) return;
    setState(() {
      saving = row;
      optimistic = next;
      failed = null;
    });
    try {
      await widget.save(next);
    } catch (_) {
      if (mounted) setState(() => failed = row);
    } finally {
      if (mounted) {
        setState(() {
          saving = null;
          optimistic = null;
        });
      }
    }
  }

  Widget error() => Semantics(
    liveRegion: true,
    child: const Text('Couldn’t save this change. Try again.'),
  );

  @override
  Widget build(BuildContext context) {
    if (loading) return const Text('Loading settings…');
    if (loadFailed) {
      return Column(
        children: [
          const Text('Settings couldn’t load.'),
          TextButton(onPressed: load, child: const Text('Try Again')),
        ],
      );
    }
    final preferences = optimistic ?? widget.preferences();
    final systemMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Practice sound'),
          value: preferences.sound,
          onChanged:
              saving == null
                  ? (value) =>
                      update('sound', preferences.copyWith(sound: value))
                  : null,
        ),
        if (failed == 'sound') error(),
        const Divider(height: 1),
        if (systemMotion)
          const ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Reduce motion'),
            subtitle: Text('On · device setting'),
          )
        else
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reduce motion'),
            value: preferences.reduceMotion,
            onChanged:
                saving == null
                    ? (value) => update(
                      'motion',
                      preferences.copyWith(reduceMotion: value),
                    )
                    : null,
          ),
        if (failed == 'motion') error(),
        const Divider(height: 1),
        AutoAdvanceSwitch(
          value: preferences.autoAdvance,
          onChanged:
              saving == null
                  ? (value) => update(
                    'advance',
                    preferences.copyWith(autoAdvance: value),
                  )
                  : null,
        ),
        if (failed == 'advance') error(),
        const SizedBox(height: 12),
        const Text('Changes apply to all learners on this device.'),
        const SizedBox(height: 24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Change Parent PIN'),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.onChangePin,
        ),
      ],
    );
  }
}

class PrivacyDataPanel extends StatefulWidget {
  const PrivacyDataPanel({
    super.key,
    required this.learner,
    required this.onDeleteHistory,
    required this.onPolicy,
  });
  final Learner? Function() learner;
  final Future<void> Function(String) onDeleteHistory;
  final VoidCallback onPolicy;

  @override
  State<PrivacyDataPanel> createState() => _PrivacyDataPanelState();
}

class _PrivacyDataPanelState extends State<PrivacyDataPanel> {
  bool deleted = false;

  Future<void> confirm(Learner learner) async {
    final result = await showDialog<bool>(
      context: context,
      builder:
          (_) => SaveConfirmation(
            title: 'Delete ${learner.name}’s practice history?',
            message:
                'This permanently removes ${learner.name}’s saved sessions and progress from this device.'
                '\n\n${learner.name}’s profile and practice defaults will be kept.',
            action: 'Delete History',
            failure:
                'Couldn’t delete ${learner.name}’s practice history. Try again.',
            save: () => widget.onDeleteHistory(learner.id),
          ),
    );
    if (mounted && result == true) setState(() => deleted = true);
  }

  @override
  Widget build(BuildContext context) {
    final learner = widget.learner();
    final heading = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Stored on this device', style: heading),
        const Text('Learner names, practice history, and settings.'),
        const SizedBox(height: 12),
        const Text(
          'Practice history stays in the app. It doesn’t sync between devices.',
        ),
        if (learner != null) ...[
          const SizedBox(height: 24),
          Text('Practice history', style: heading),
          Text(learner.name),
          if (learner.history.isEmpty)
            Semantics(
              liveRegion: deleted,
              child: Text(
                deleted
                    ? '${learner.name}’s practice history was deleted.'
                    : 'No practice history is saved for ${learner.name}.',
              ),
            )
          else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Semantics(
                label: 'Delete practice history for ${learner.name}',
                excludeSemantics: true,
                child: const Text('Delete Practice History'),
              ),
              textColor: Theme.of(context).colorScheme.error,
              onTap: () => confirm(learner),
            ),
            Text(
              '${learner.name}’s profile and practice defaults will be kept.',
            ),
          ],
        ],
        const SizedBox(height: 24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Privacy Policy'),
          trailing: const Icon(Icons.chevron_right),
          onTap: widget.onPolicy,
        ),
      ],
    );
  }
}

class PreviewPrivacyPolicy extends StatelessWidget {
  const PreviewPrivacyPolicy({super.key});

  @override
  Widget build(BuildContext context) => const Text(
    'This preview saves learner nicknames, practice settings, submitted answers, '
    'and session history on this device. The app uses practice results to show '
    'progress and recommend review.\n\n'
    'The app does not require an account, sync practice history, serve ads, '
    'or collect analytics. Parent PIN and recovery code verification data '
    'stays on the device.\n\n'
    'You can clear practice history in Privacy & Data or remove a learner in Learners.',
  );
}
