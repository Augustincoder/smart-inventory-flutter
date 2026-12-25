import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_tokens.dart';
import '../domain/barcode_debouncer.dart';
import '../domain/barcode_payload.dart';

enum ScannerMode { continuous, single }

/// Reusable Android camera barcode scanner with torch toggle and 1500ms debounce.
class AndroidCameraScanner extends StatefulWidget {
  const AndroidCameraScanner({
    required this.onCodeDetected,
    this.mode = ScannerMode.continuous,
    this.paused = false,
    this.deferFeedback = false,
    this.onClose,
    super.key,
  });

  final ValueChanged<String> onCodeDetected;
  final ScannerMode mode;
  final bool paused;
  final bool deferFeedback;
  final VoidCallback? onClose;

  @override
  State<AndroidCameraScanner> createState() => _AndroidCameraScannerState();
}

class _AndroidCameraScannerState extends State<AndroidCameraScanner>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
  );
  late final BarcodeDebouncer _debouncer = BarcodeDebouncer(
    requireFrameExit: widget.mode == ScannerMode.continuous,
  );

  Timer? _flashTimer;
  Timer? _hintTimer;
  bool _flashHighlight = false;
  bool _singleHandled = false;
  bool _allowQr = false;
  String? _hintText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant AndroidCameraScanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused && !widget.paused) {
      _debouncer.clearVisible();
    }
  }

  void _toggleQrMode() {
    if (widget.mode == ScannerMode.single && _singleHandled) return;
    _hintTimer?.cancel();
    setState(() {
      _allowQr = !_allowQr;
      _hintText = null;
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _hintTimer?.cancel();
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
    if (widget.paused) return;
    if (widget.mode == ScannerMode.single && _singleHandled) return;

    final visibleCodes = <String>{
      for (final b in capture.barcodes)
        if ((b.rawValue ?? '').trim().isNotEmpty) b.rawValue!.trim(),
    };
    _debouncer.observeFrame(visibleCodes);

    final decision = BarcodePayload.selectFromCandidates(
      capture.barcodes.map(
        (b) => BarcodeCandidate(
          raw: b.rawValue ?? '',
          is1D: _isBarcodeSymbology(b.format),
        ),
      ),
      allowQr: _allowQr,
    );

    final code = decision.acceptedCode;
    if (code == null) {
      if (decision.rejectionHint case final hint?) {
        _showHint(hint);
      }
      return;
    }

    _hintTimer?.cancel();
    if (_hintText != null && mounted) {
      setState(() => _hintText = null);
    }

    if (widget.mode == ScannerMode.single) {
      _singleHandled = true;
      if (!widget.deferFeedback) {
        unawaited(HapticFeedback.mediumImpact());
      }
      unawaited(_controller.stop());
      widget.onCodeDetected(code);
      return;
    }

    if (_debouncer.shouldAccept(code)) {
      if (!widget.deferFeedback) {
        unawaited(HapticFeedback.mediumImpact());
      }
      _triggerFlash();
      widget.onCodeDetected(code);
    }
  }

  /// Extra guard for platforms that ignore the requested [formats].
  bool _isBarcodeSymbology(BarcodeFormat format) {
    return format != BarcodeFormat.qrCode &&
        format != BarcodeFormat.microQrCode &&
        format != BarcodeFormat.dataMatrix &&
        format != BarcodeFormat.aztec &&
        format != BarcodeFormat.pdf417 &&
        format != BarcodeFormat.maxiCode;
  }

  void _showHint(String message) {
    if (!mounted) return;
    _hintTimer?.cancel();
    if (_hintText != message) setState(() => _hintText = message);
    _hintTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _hintText = null);
    });
  }

  void _triggerFlash() {
    if (!mounted) return;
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
              final uzMsg = switch (error.errorCode) {
                MobileScannerErrorCode.permissionDenied =>
                  'Kameraga ruxsat berilmagan — telefon sozlamalaridan ruxsat bering',
                MobileScannerErrorCode.unsupported =>
                  'Bu qurilmada kamera skaneri qo\'llab-quvvatlanmaydi',
                MobileScannerErrorCode.controllerUninitialized =>
                  'Kamera tayyorlanmoqda',
                _ => 'Kamera ochilmadi — qayta urinib ko\'ring',
              };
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
                      uzMsg,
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
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _flashHighlight
                      ? AppColors.emerald
                      : Colors.white.withValues(alpha: 0.4),
                  width: _flashHighlight ? 4 : 2,
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              child: _hintText == null
                  ? const SizedBox.shrink()
                  : Container(
                      key: ValueKey<String>(_hintText!),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.qr_code_2_rounded,
                            size: 16,
                            color: AppColors.amber,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _hintText!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                height: 1.25,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: FractionallySizedBox(
                widthFactor: 0.78,
                heightFactor: _allowQr ? 0.56 : 0.34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _flashHighlight
                          ? AppColors.emerald
                          : Colors.white.withValues(alpha: 0.65),
                      width: 2,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _allowQr
                            ? 'Shtrix-kod + QR'
                            : 'Shtrix-kodni shu yerga tuting',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            child: Material(
              color: _allowQr
                  ? AppColors.amber.withValues(alpha: 0.92)
                  : Colors.black54,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: _toggleQrMode,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: 16,
                          color: _allowQr ? Colors.black : Colors.white70,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _allowQr ? 'QR ham yoqiq' : 'Faqat shtrix-kod',
                          style: TextStyle(
                            color: _allowQr ? Colors.black : Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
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
