import 'package:flutter/material.dart';

import '../services/study_gate_service.dart';

/// Wraps WatchScreen / ReadingPage / DownloadedWatchPage so the player or
/// reader controller is never even created until today's study goal passes.
class StudyGateBarrier extends StatefulWidget {
  final String mediaType; // "anime" or "manga"
  final String contentId;
  final Widget child;

  const StudyGateBarrier({
    super.key,
    required this.mediaType,
    required this.contentId,
    required this.child,
  });

  @override
  State<StudyGateBarrier> createState() => _StudyGateBarrierState();
}

class _StudyGateBarrierState extends State<StudyGateBarrier> {
  bool _loading = true;
  bool _allowed = false;
  StudyGateStatus? _status;

  @override
  void initState() {
    super.initState();
    if (!StudyGateService.isConfigured) {
      _loading = false;
      _allowed = true;
      return;
    }
    _check();
  }

  Future<void> _check() async {
    setState(() => _loading = true);
    final res = await StudyGateService.checkAccess(
      mediaType: widget.mediaType,
      contentId: widget.contentId,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _allowed = res.allowed;
      _status = res.status;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed) return widget.child;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0D),
      body: SafeArea(
        child: Center(
          child: _loading
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFF3B82F6)),
                    SizedBox(height: 14),
                    Text(
                      'Checking today\'s Anki goal…',
                      style: TextStyle(color: Colors.white70, fontSize: 13.5),
                    ),
                  ],
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: StudyGateCard(
                      status: _status ??
                          StudyGateStatus.lockedError('Could not verify goal.'),
                      mediaType: widget.mediaType,
                      checking: _loading,
                      onClose: () => Navigator.of(context).maybePop(),
                      onRecheck: _check,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class StudyGateCard extends StatelessWidget {
  final StudyGateStatus status;
  final String mediaType;
  final bool checking;
  final VoidCallback onClose;
  final VoidCallback onRecheck;

  const StudyGateCard({
    super.key,
    required this.status,
    required this.mediaType,
    required this.checking,
    required this.onClose,
    required this.onRecheck,
  });

  Widget _progressRow(String label, int done, int goal) {
    final pct = goal <= 0 ? 1.0 : (done / goal).clamp(0.0, 1.0);
    final met = done >= goal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
            Text(
              '$done / $goal',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: met ? const Color(0xFF34D399) : Colors.white70,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 8,
            backgroundColor: Colors.white12,
            valueColor: AlwaysStoppedAnimation<Color>(
              met ? const Color(0xFF34D399) : const Color(0xFF3B82F6),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAnime = mediaType == 'anime';
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.lock_rounded, color: Color(0xFFF59E0B), size: 24),
              const SizedBox(width: 10),
              Text(
                isAnime ? 'Episode Locked' : 'Chapter Locked',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            status.error ??
                (status.mode == 'credit'
                    ? 'Earn an episode credit by completing Anki reviews or JEE PYQs on your Mac.'
                    : 'Finish today\'s Anki goal on your Mac to unlock ${isAnime ? "anime" : "manga"}.'),
            style: const TextStyle(fontSize: 13, color: Colors.white70),
          ),
          const SizedBox(height: 16),
          if (status.mode == 'daily') ...[
            _progressRow('Anki Reviews', status.reviewsDone, status.reviewsGoal),
            const SizedBox(height: 12),
            _progressRow('JEE PYQs', status.pyqsDone, status.pyqsGoal),
          ] else ...[
            Text(
              'Today: ${status.reviewsDone} reviews · ${status.pyqsDone} PYQs',
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
            const SizedBox(height: 6),
            Text(
              'Credits left: ${status.creditsRemaining} '
              '(earned ${status.episodesEarned}, used ${status.episodesUsed})',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFF59E0B),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onClose,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: checking ? null : onRecheck,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Check Again'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class StudyGateDialog extends StatefulWidget {
  final StudyGateStatus initialStatus;
  final String mediaType;
  final String contentId;

  const StudyGateDialog({
    super.key,
    required this.initialStatus,
    required this.mediaType,
    required this.contentId,
  });

  @override
  State<StudyGateDialog> createState() => _StudyGateDialogState();
}

class _StudyGateDialogState extends State<StudyGateDialog> {
  late StudyGateStatus _status;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
  }

  Future<void> _recheck() async {
    setState(() => _checking = true);
    final res = await StudyGateService.checkAccess(
      mediaType: widget.mediaType,
      contentId: widget.contentId,
    );
    if (!mounted) return;
    setState(() {
      _status = res.status;
      _checking = false;
    });
    if (res.allowed) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20),
      child: StudyGateCard(
        status: _status,
        mediaType: widget.mediaType,
        checking: _checking,
        onClose: () => Navigator.of(context).pop(false),
        onRecheck: _recheck,
      ),
    );
  }
}
