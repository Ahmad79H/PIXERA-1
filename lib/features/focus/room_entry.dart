import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/room.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/components/material_kit.dart';
import '../../providers.dart';
import 'focus_controller.dart';
import 'permission_gate.dart';

/// Create / Join segmented entry. Hidden entries (10-digit search code and the
/// 6s long-press on the shelf title) both land in [showJoinRoomSheet].
class RoomEntry extends ConsumerStatefulWidget {
  const RoomEntry({super.key, this.initialTab = 0, this.prefilledCode});

  final int initialTab;
  final String? prefilledCode;

  @override
  ConsumerState<RoomEntry> createState() => _RoomEntryState();
}

class _RoomEntryState extends ConsumerState<RoomEntry> {
  late int _tab = widget.initialTab;
  late String _code = widget.prefilledCode ?? generateRoomCode();
  final TextEditingController _joinCode = TextEditingController();
  final TextEditingController _createPassword = TextEditingController();
  final TextEditingController _joinPassword = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;
  bool _showGate = false;

  @override
  void dispose() {
    _joinCode.dispose();
    _createPassword.dispose();
    _joinPassword.dispose();
    super.dispose();
  }

  void _regenerate() => setState(() => _code = generateRoomCode());

  Future<void> _create() async {
    if (_createPassword.text.trim().length < 4) {
      setState(() => _error = 'Room password must be at least 4 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(focusControllerProvider).create(_createPassword.text, roomCode: _code);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    final code = _joinCode.text.trim();
    if (!FocusRoom.roomCodePattern.hasMatch(code)) {
      setState(() => _error = 'Room code must be exactly 10 digits.');
      return;
    }
    if (_joinPassword.text.isEmpty) {
      setState(() => _error = 'Please enter the room password.');
      return;
    }
    final active = ref.read(roomSessionProvider);
    if (active != null && active.roomCode != code) {
      setState(() => _error = 'Disconnect from room ${active.roomCode} first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(focusControllerProvider).join(code, _joinPassword.text);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (_showGate) {
      return PermissionGate(
        onReady: () => setState(() => _showGate = false),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
      children: <Widget>[
        Text('Focus Room',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink)),
        const SizedBox(height: 6),
        Text(
          'A private 2-person room that shares live app activity, end-to-end encrypted with a password only you two know.',
          style: TextStyle(fontSize: 13, height: 1.5, color: palette.inkSoft),
        ),
        const SizedBox(height: 18),
        SegmentedButton<int>(
          segments: const <ButtonSegment<int>>[
            ButtonSegment<int>(value: 0, label: Text('Create')),
            ButtonSegment<int>(value: 1, label: Text('Join')),
          ],
          selected: <int>{_tab},
          onSelectionChanged: (value) => setState(() {
            _tab = value.first;
            _error = null;
          }),
        ),
        const SizedBox(height: 18),
        if (_tab == 0) ...<Widget>[
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const MonoLabel('Room code'),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        _code,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 5,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Regenerate',
                      onPressed: _regenerate,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Share this 10-digit code and the password with your partner.',
                  style: TextStyle(fontSize: 12, color: palette.inkSoft),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _createPassword,
            obscureText: _hidePassword,
            decoration: InputDecoration(
              hintText: 'Room password (min 4 characters)',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
                icon: Icon(_hidePassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              ),
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(label: 'Create room', busy: _busy, onPressed: _create),
        ] else ...<Widget>[
          TextField(
            controller: _joinCode,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: '10-digit room code'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _joinPassword,
            obscureText: _hidePassword,
            decoration: InputDecoration(
              hintText: 'Room password',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
                icon: Icon(_hidePassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              ),
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(label: 'Join room', busy: _busy, onPressed: _join),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 14),
          Text(_error!, style: TextStyle(color: palette.negative, fontSize: 12.5, height: 1.5)),
        ],
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => setState(() => _showGate = true),
          icon: const Icon(Icons.shield_outlined, size: 18),
          label: const Text('Review permissions & consent'),
        ),
      ],
    );
  }
}

/// Modal join flow used by the hidden entries.
Future<void> showJoinRoomSheet(BuildContext context, {String? prefilledCode}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: RoomEntry(initialTab: 1, prefilledCode: prefilledCode),
    ),
  );
}
