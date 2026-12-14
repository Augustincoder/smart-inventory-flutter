import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../domain/barcode_debouncer.dart';
import '../domain/barcode_payload.dart';

/// 1D retail symbologies only. 2D codes (`qrCode`, `aztec`, `pdf417`,
/// `dataMatrix`) carry marketing text and links on many Uzbek labels, and
/// feeding those into product lookup only produces "tovar topilmadi".
const List<BarcodeFormat> retailBarcodeFormats = <BarcodeFormat>[
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.code39,
  BarcodeFormat.code93,
  BarcodeFormat.codabar,
  BarcodeFormat.itf2of5WithChecksum,
  BarcodeFormat.itf14,
  BarcodeFormat.dataBar,
  BarcodeFormat.dataBarExpanded,
];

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
  late MobileScannerController _controller;
  final BarcodeDebouncer _debouncer = BarcodeDebouncer();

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
    _controller = _createController(allowQr: _allowQr);
  }

  MobileScannerController _createController({required bool allowQr}) {
    return MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      formats: allowQr ? const <BarcodeFormat>[BarcodeFormat.all] : retailBarcodeFormats,
    );
  }

  void _toggleQrMode() {
    if (widget.mode == ScannerMode.single && _singleHandled) return;
    final nextAllowQr = !_allowQr;
    final oldController = _controller;
    _controller = _createController(allowQr: nextAllowQr);
    _hintTimer?.cancel();
    setState(() {
      _allowQr = nextAllowQr;
      _hintText = null;
    });
    unawaited(oldController.dispose());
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
    if (widget.mode == ScannerMode.single && _singleHandled) return;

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
      unawaited(HapticFeedback.mediumImpact());
      unawaited(_controller.stop());
      widget.onCodeDetected(code);
      return;
    }

    if (_debouncer.shouldAccept(code)) {
      unawaited(HapticFeedback.mediumImpact());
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
    _hintTimer?.cancel();
    if (_hintText != message) setState(() => _hintText = message);
    _hintTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _hintText = null);
    });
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
            key: ValueKey<bool>(_allowQr),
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
            left: 12,
            right: 12,
            bottom: 12,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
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
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.qr_code_2_rounded,
                            size: 16,
                            color: Colors.amberAccent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _hintText!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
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
                      color:
                          _flashHighlight
                              ? Colors.greenAccent
                              : Colors.white.withValues(alpha: 0.65),
                      width: 2,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _allowQr ? 'Shtrix-kod + QR' : 'Shtrix-kodni shu yerga tuting',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          shadows: const [
                            Shadow(blurRadius: 4, color: Colors.black87),
                          ],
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
              color:
                  _allowQr
                      ? Colors.amber.shade700.withValues(alpha: 0.9)
                      : Colors.black54,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: _toggleQrMode,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.qr_code_2_rounded,
                        size: 15,
                        color: _allowQr ? Colors.black : Colors.white70,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _allowQr ? 'QR ham yoqiq' : 'Faqat shtrix-kod',
                        style: TextStyle(
                          color: _allowQr ? Colors.black : Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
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
