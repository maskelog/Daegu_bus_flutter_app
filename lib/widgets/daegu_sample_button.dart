import 'dart:async';

import 'package:flutter/material.dart';

import '../services/precision_bus_positions.dart';

/// A cooldown timer can only re-enable the button, never request new data.
class DaeguSampleButton extends StatefulWidget {
  const DaeguSampleButton({
    super.key,
    required this.positions,
    required this.routeId,
    required this.onSample,
    this.compact = false,
  });

  final bool compact;
  final PrecisionBusPositions positions;
  final String routeId;
  final ValueChanged<BusPositionSnapshot> onSample;

  @override
  State<DaeguSampleButton> createState() => _DaeguSampleButtonState();
}

class _DaeguSampleButtonState extends State<DaeguSampleButton> {
  Timer? _cooldown;
  bool _busy = false;
  String? _until;

  Future<void> _read() async {
    if (_busy || _cooldown != null) return;
    setState(() => _busy = true);
    final data = await widget.positions.sample(widget.routeId);
    if (!mounted) return;
    final next = Duration(seconds: data.retryAfter);
    final resume = DateTime.now().add(next);
    setState(() {
      _busy = false;
      _until = [
        resume.hour,
        resume.minute,
        resume.second,
      ].map((n) => n.toString().padLeft(2, '0')).join(':');
    });
    _cooldown = Timer(next, () {
      if (mounted) {
        setState(() {
          _cooldown = null;
          _until = null;
        });
      }
    });
    if (data.snapshot.buses.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            widget.compact
                ? '지금은 초정밀 위치를 확인할 수 없습니다.'
                : '새 초정밀 위치가 없어 기존 지도를 유지합니다.',
          ),
        ),
      );
      return;
    }
    widget.onSample(data.snapshot);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.positions.canSample(widget.routeId)) {
      return const SizedBox.shrink();
    }
    return FilledButton.tonalIcon(
      icon: const Icon(Icons.my_location_rounded, size: 18),
      onPressed: _busy || _cooldown != null ? null : _read,
      label: Text(
        _busy
            ? '조회 중…'
            : _until != null
            ? '$_until 이후 다시 조회'
            : widget.compact
            ? '초정밀'
            : '대구 초정밀 · 일부 조회',
      ),
    );
  }

  @override
  void dispose() {
    _cooldown?.cancel();
    super.dispose();
  }
}
