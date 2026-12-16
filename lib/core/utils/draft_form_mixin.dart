import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/draft_store.dart';
import 'debounced_saver.dart';

/// Keeps an in-progress form in SQLite so backgrounding the app, switching
/// tasks, or an Android process kill never loses typed work.
///
/// Implementers provide a stable [draftKey], serialize their fields in
/// [collectDraft] and hydrate them in [applyDraft].
mixin DraftFormMixin<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  DebouncedSaver? _draftSaver;
  bool _draftRestored = false;
  bool _userEdited = false;
  int _draftOpSeq = 0;

  /// Unique key for this form instance (include the entity id when relevant).
  String get draftKey;

  /// Usually `true` for create flows; disable to avoid clobbering loaded data.
  bool get draftEnabled => true;

  Map<String, dynamic> collectDraft();

  void applyDraft(Map<String, dynamic> data);

  /// Whether [restoreDraft] actually restored saved work.
  bool get draftWasRestored => _draftRestored;

  Future<void> restoreDraft() async {
    if (!draftEnabled) return;
    final seqAtStart = _draftOpSeq;
    Map<String, dynamic>? data;
    try {
      data = await ref.read(draftStoreProvider).load(draftKey);
    } catch (_) {
      await _deleteDraft();
      return;
    }
    if (!mounted || data == null || _userEdited || seqAtStart != _draftOpSeq) {
      return;
    }
    try {
      applyDraft(data);
      setState(() => _draftRestored = true);
    } catch (_) {
      await _deleteDraft();
    }
  }

  void dismissDraftBanner() {
    if (!_draftRestored) return;
    setState(() => _draftRestored = false);
  }

  /// Call from every field's `onChanged` (and toggles) to persist changes.
  void scheduleDraftSave() {
    _userEdited = true;
    if (!draftEnabled) return;
    _draftSaver ??= DebouncedSaver(() => _persistDraft());
    _draftSaver!.schedule();
  }

  Future<void> _persistDraft() async {
    if (!draftEnabled || !mounted) return;
    final seq = ++_draftOpSeq;
    final payload = collectDraft();
    try {
      if (_isBlank(payload)) {
        await _deleteDraft();
        return;
      }
      if (seq != _draftOpSeq || !mounted) return;
      await ref.read(draftStoreProvider).save(draftKey, payload);
    } catch (_) {
      // Draft persistence is best-effort.
    }
  }

  /// Removes the stored draft, e.g. after a successful save.
  Future<void> clearDraft() async {
    _draftOpSeq++;
    _draftSaver?.dispose();
    _draftSaver = null;
    _draftRestored = false;
    await _deleteDraft();
  }

  Future<void> _deleteDraft() async {
    try {
      await ref.read(draftStoreProvider).delete(draftKey);
    } catch (_) {
      // Draft cleanup is best-effort.
    }
  }

  void disposeDraft() {
    _draftSaver?.dispose();
    _draftSaver = null;
  }

  static bool _isBlank(Map<String, dynamic> payload) {
    for (final value in payload.values) {
      if (value == null) continue;
      if (value is String && value.trim().isNotEmpty) return false;
      if (value is bool && value) return false;
      if (value is num && value != 0) return false;
      if (value is Map && value.isNotEmpty) return false;
      if (value is List && value.isNotEmpty) return false;
    }
    return true;
  }
}
