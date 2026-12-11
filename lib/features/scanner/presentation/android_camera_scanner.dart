import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../domain/barcode_debouncer.dart';

enum ScannerMode { continuous, single }

/// Reusable Android camera barcode scanner with torch toggle and 1500ms debounce.
class AndroidCameraScanner extends StatefulWidget {
  const AndroidCameraScanner({
    required this.onCodeDetected,
    this.mode = ScannerMode.continuous,
    this.onClose,
    super.key,
  });

  final ValueChanged<String> onCodeDetected;
  final ScannerMode mode;
  final VoidCallback? onClose;

  @override
  State<AndroidCameraScanner> createState() => _AndroidCameraScannerState();
}

class _AndroidCameraScannerState extends State<AndroidCameraScanner>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
  );
  final BarcodeDebouncer _debouncer = BarcodeDebouncer();

  Timer? _flashTimer;
  bool _flashHighlight = false;
  bool _singleHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.mode == ScannerMode.single && _singleHandled) return;
      unawaited(_controller.start());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_controller.stop());
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
    } catch (_) {}
  }

  void _handleDetect(BarcodeCapture capture) {
    if (widget.mode == ScannerMode.single && _singleHandled) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;

      if (widget.mode == ScannerMode.single) {
        _singleHandled = true;
        unawaited(HapticFeedback.mediumImpact());
        unawaited(_controller.stop());
        widget.onCodeDetected(raw);
        return;
      }

      if (_debouncer.shouldAccept(raw)) {
        unawaited(HapticFeedback.mediumImpact());
        _triggerFlash();
        widget.onCodeDetected(raw);
        return;
      }
    }
  }

  void _triggerFlash() {
    _flashTimer?.cancel();
    setState(() => _flashHighlight = true);
    _flashTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        setState(() => _flashHighlight = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _handleDetect,
            errorBuilder: (context, error) {
              return Container(
                color: Colors.black87,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.no_photography_outlined,
                      color: Colors.white70,
                      size: 32,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Kamera ochilmadi: ${error.errorCode.name}',
                      style: const TextStyle(color: Colors.white70),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              );
            },
          ),
          IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color:
                      _flashHighlight
                          ? Colors.greenAccent
                          : Colors.white.withValues(alpha: 0.4),
                  width: _flashHighlight ? 4 : 2,
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: Row(
              children: [
                ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _controller,
                  builder: (context, state, _) {
                    final torchOn = state.torchState == TorchState.on;
                    final unavailable =
                        state.torchState == TorchState.unavailable;
                    return IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor:
                            torchOn ? Colors.amberAccent : Colors.white,
                      ),
                      onPressed: unavailable ? null : () => unawaited(_toggleTorch()),
                      icon: Icon(
                        torchOn
                            ? Icons.flash_on_rounded
                            : Icons.flash_off_rounded,
                      ),
                    );
                  },
                ),
                if (widget.onClose != null) ...[
                  const SizedBox(width: 6),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens a modal bottom sheet for single-shot barcode scanning.
Future<String?> showSingleBarcodeScannerSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            height: 320,
            child: AndroidCameraScanner(
              mode: ScannerMode.single,
              onClose: () => Navigator.of(sheetContext).pop(),
              onCodeDetected: (code) => Navigator.of(sheetContext).pop(code),
            ),
          ),
        ),
      );
    },
  );
}
