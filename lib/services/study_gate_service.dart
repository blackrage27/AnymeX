import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../widgets/study_gate_dialog.dart';

/// Reads & optionally updates `study_gate.json` in a private GitHub Gist
/// pushed by the Anki JEE Question Importer desktop add-on.
///
/// Zero external package dependencies (uses dart:io HttpClient only).
class StudyGateStatus {
  final String date;
  final String mode; // "daily" or "credit"
  final int reviewsDone;
  final int reviewsGoal;
  final int pyqsDone;
  final int pyqsGoal;
  final int episodesEarned;
  final int episodesUsed;
  final List<String> consumedIds;
  final bool unlocked;
  final String? error;

  const StudyGateStatus({
    required this.date,
    required this.mode,
    required this.reviewsDone,
    required this.reviewsGoal,
    required this.pyqsDone,
    required this.pyqsGoal,
    required this.episodesEarned,
    required this.episodesUsed,
    required this.consumedIds,
    required this.unlocked,
    this.error,
  });

  int get creditsRemaining => (episodesEarned - episodesUsed).clamp(0, 9999);

  factory StudyGateStatus.lockedError(String message) {
    return StudyGateStatus(
      date: StudyGateService.todayString(),
      mode: 'daily',
      reviewsDone: 0,
      reviewsGoal: 50,
      pyqsDone: 0,
      pyqsGoal: 5,
      episodesEarned: 0,
      episodesUsed: 0,
      consumedIds: const [],
      unlocked: false,
      error: message,
    );
  }

  factory StudyGateStatus.fromJson(Map<String, dynamic> map) {
    final today = StudyGateService.todayString();
    final date = (map['date'] ?? '').toString();
    final isToday = date == today;

    final mode = (map['mode'] ?? 'daily').toString().toLowerCase();
    final revDone = isToday ? _asInt(map['reviews_done']) : 0;
    final revGoal = _asInt(map['reviews_goal'], fallback: 50);
    final pyqDone = isToday ? _asInt(map['pyqs_done']) : 0;
    final pyqGoal = _asInt(map['pyqs_goal'], fallback: 5);
    final earned = isToday ? _asInt(map['episodes_earned']) : 0;
    final used = isToday ? _asInt(map['episodes_used']) : 0;
    final rawIds = isToday && map['consumed_ids'] is List
        ? (map['consumed_ids'] as List).map((e) => e.toString()).toList()
        : <String>[];

    final unlocked = isToday &&
        (mode == 'credit'
            ? earned > used
            : (revDone >= revGoal && pyqDone >= pyqGoal));

    return StudyGateStatus(
      date: date,
      mode: mode,
      reviewsDone: revDone,
      reviewsGoal: revGoal,
      pyqsDone: pyqDone,
      pyqsGoal: pyqGoal,
      episodesEarned: earned,
      episodesUsed: used,
      consumedIds: rawIds,
      unlocked: unlocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        'mode': mode,
        'reviews_done': reviewsDone,
        'reviews_goal': reviewsGoal,
        'pyqs_done': pyqsDone,
        'pyqs_goal': pyqsGoal,
        'episodes_earned': episodesEarned,
        'episodes_used': episodesUsed,
        'consumed_ids': consumedIds.length > 60
            ? consumedIds.sublist(consumedIds.length - 60)
            : consumedIds,
        'unlocked': unlocked,
        'updated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      };

  static int _asInt(dynamic v, {int fallback = 0}) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }
}

class StudyGateService {
  StudyGateService._();

  static const String _gistFile = 'study_gate.json';

  /// Passed at build time in GitHub Actions via:
  ///   --dart-define=GATE_GIST_ID=... --dart-define=GATE_GITHUB_TOKEN=...
  static const String _gistId =
      String.fromEnvironment('GATE_GIST_ID', defaultValue: '');
  static const String _githubToken =
      String.fromEnvironment('GATE_GITHUB_TOKEN', defaultValue: '');

  static bool get isConfigured =>
      _gistId.isNotEmpty && _githubToken.isNotEmpty;

  static String todayString() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static Future<StudyGateStatus> fetchStatus() async {
    if (!isConfigured) {
      return StudyGateStatus.lockedError(
        'Study Gate is not configured (missing GATE_GIST_ID or GATE_GITHUB_TOKEN).',
      );
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse('https://api.github.com/gists/$_gistId');
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('Authorization', 'Bearer $_githubToken');
      req.headers.set('X-GitHub-Api-Version', '2022-11-28');
      req.headers.set('User-Agent', 'AnymeX-StudyGate/1.0');

      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        return StudyGateStatus.lockedError(
          'Could not check study progress (HTTP ${resp.statusCode}).',
        );
      }
      final root = jsonDecode(body) as Map<String, dynamic>;
      final files = root['files'] as Map<String, dynamic>? ?? {};
      final fileObj = files[_gistFile] as Map<String, dynamic>? ?? {};
      final rawContent = (fileObj['content'] ?? '').toString();
      if (rawContent.isEmpty) {
        return StudyGateStatus.lockedError(
          'study_gate.json is empty. Sync once from Anki on your Mac.',
        );
      }
      return StudyGateStatus.fromJson(
        jsonDecode(rawContent) as Map<String, dynamic>,
      );
    } catch (_) {
      return StudyGateStatus.lockedError(
        'Offline or network error. Connect to internet to verify today\'s study goal.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Checks whether `mediaType:contentId` is allowed right now.
  /// In Credit Mode, consumes 1 credit on first launch today.
  static Future<({bool allowed, StudyGateStatus status})> checkAccess({
    required String mediaType,
    required String contentId,
  }) async {
    if (!isConfigured) {
      return (
        allowed: true,
        status: StudyGateStatus.lockedError('Not configured'),
      );
    }

    final status = await fetchStatus();
    final key = '${todayString()}:$mediaType:$contentId';

    if (status.mode == 'credit') {
      if (status.consumedIds.contains(key)) {
        return (allowed: true, status: status);
      }
      if (status.creditsRemaining > 0) {
        final ok = await _consumeCredit(status, key);
        if (ok) {
          return (allowed: true, status: status);
        }
      }
      return (allowed: false, status: status);
    }

    return (allowed: status.unlocked, status: status);
  }

  static Future<bool> _consumeCredit(
    StudyGateStatus current,
    String key,
  ) async {
    if (current.consumedIds.contains(key)) return true;
    if (current.creditsRemaining <= 0) return false;

    final updated = StudyGateStatus(
      date: current.date,
      mode: current.mode,
      reviewsDone: current.reviewsDone,
      reviewsGoal: current.reviewsGoal,
      pyqsDone: current.pyqsDone,
      pyqsGoal: current.pyqsGoal,
      episodesEarned: current.episodesEarned,
      episodesUsed: current.episodesUsed + 1,
      consumedIds: [...current.consumedIds, key],
      unlocked: (current.episodesEarned - (current.episodesUsed + 1)) > 0,
    );

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse('https://api.github.com/gists/$_gistId');
      final req = await client.patchUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('Authorization', 'Bearer $_githubToken');
      req.headers.set('X-GitHub-Api-Version', '2022-11-28');
      req.headers.set('User-Agent', 'AnymeX-StudyGate/1.0');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'files': {
          _gistFile: {'content': jsonEncode(updated.toJson())},
        },
      }));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      await resp.drain();
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> ensureUnlocked(
    BuildContext context, {
    required String mediaType,
    required String contentId,
  }) async {
    final res = await checkAccess(mediaType: mediaType, contentId: contentId);
    if (res.allowed) return true;
    if (!context.mounted) return false;

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => StudyGateDialog(
        initialStatus: res.status,
        mediaType: mediaType,
        contentId: contentId,
      ),
    );
    return ok == true;
  }
}
