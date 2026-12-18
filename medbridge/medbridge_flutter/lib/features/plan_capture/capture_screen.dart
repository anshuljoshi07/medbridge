import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:med_ui/med_ui.dart';

import '../../core/label_ocr/label_ocr.dart' as web_ocr;
import '../../core/services.dart';
import '../../core/services/camera_outcome.dart';
import '../../core/services/device_services.dart';
import 'plan_capture_notifier.dart';

/// "Scan papers" (A13.4). On phones this hosts the native document scanner
/// + ML Kit OCR; in the browser a page photo or picture file is read in the
/// page, and typed or pasted text or the synthetic sample also work. Images
/// are never stored.
class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key});

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  final _text = TextEditingController();
  bool _busy = false;
  CameraOutcome? _outcome;
  bool _webReading = false;
  bool _webFailed = false;
  double? _webProgress;

  /// A full page holds small print, so it is read at a higher resolution
  /// than a bottle label.
  static const _pageMaxSidePx = 2400;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _add(String text) async {
    setState(() => _busy = true);
    await ref.read(hapticsProvider).tick();
    await ref.read(planCaptureProvider.notifier).addPage(text);
    if (!mounted) return;
    _text.clear();
    setState(() => _busy = false);
  }

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _outcome = null;
    });
    await ref.read(hapticsProvider).tick();
    final outcome = await ref.read(planCaptureProvider.notifier).scanPages();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  /// Browser only: reads a page photo into the text box. Not added straight
  /// away: OCR of a photographed page is noisy, so the person checks first.
  Future<void> _webPhoto() async {
    final outcome = await ref
        .read(web_ocr.labelOcrProvider)
        .pickAndRead(
          cameraOnly: false,
          maxSidePx: _pageMaxSidePx,
          onPicked: () {
            if (mounted) {
              setState(() {
                _webReading = true;
                _webFailed = false;
                _webProgress = null;
              });
            }
          },
          onProgress: (p) {
            if (mounted) setState(() => _webProgress = p);
          },
        );
    if (!mounted) return;
    setState(() {
      _webReading = false;
      switch (outcome) {
        case web_ocr.OcrRead(:final lines):
          _text.text = lines.join('\n');
        case web_ocr.OcrCancelled():
          break;
        case web_ocr.OcrFailed():
          _webFailed = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = MedL10n.of(context);
    final d = MedDims.of(context);
    final state = ref.watch(planCaptureProvider);
    final canScan = ref.watch(docScanProvider).isAvailable;
    final canWebPhoto =
        !canScan && ref.watch(web_ocr.labelOcrProvider).available;
    final message = _outcome == null ? null : cameraMessage(l, _outcome!);
    return Scaffold(
      appBar: AppBar(title: Text(l.scanPapers)),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: d.maxContentWidth),
          child: ListView(
            padding: EdgeInsetsDirectional.all(d.gapM),
            children: [
              Text(
                l.cameraPrimer,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              SizedBox(height: d.gapM),
              if (canScan) ...[
                BigButton(
                  label: l.scanPagesCamera,
                  icon: Icons.document_scanner,
                  onPressed: _busy ? null : _scan,
                ),
                SizedBox(height: d.gapM),
              ],
              if (canWebPhoto) ...[
                BigButton(
                  label: !_webReading
                      ? l.pagePhoto
                      : _webProgress == null
                      ? l.pageReading
                      : l.pageReadingPercent((_webProgress! * 100).round()),
                  icon: Icons.document_scanner,
                  onPressed: _webReading || _busy ? null : _webPhoto,
                ),
                SizedBox(height: d.gapS),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _webFailed
                        ? l.pagePhotoFailed
                        : _webReading && _webProgress == null
                        ? l.scanPreparing
                        : l.pagePhotoHint,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                SizedBox(height: d.gapM),
              ],
              if (message != null)
                Padding(
                  padding: EdgeInsetsDirectional.only(bottom: d.gapM),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              if (state.pages > 0)
                Padding(
                  padding: EdgeInsetsDirectional.only(bottom: d.gapM),
                  child: Row(
                    children: [
                      const Icon(Icons.filter_none),
                      SizedBox(width: d.gapS),
                      Text(l.pages(state.pages)),
                    ],
                  ),
                ),
              TextField(
                controller: _text,
                minLines: 6,
                maxLines: 14,
                decoration: InputDecoration(
                  labelText: l.pasteOrType,
                  alignLabelWithHint: true,
                ),
              ),
              SizedBox(height: d.gapM),
              BigButton(
                label: l.addPage,
                icon: Icons.add,
                secondary: true,
                onPressed: _busy ? null : () => _add(_text.text),
              ),
              SizedBox(height: d.gapS),
              BigButton(
                label: l.useSampleR,
                icon: Icons.science,
                secondary: true,
                onPressed: _busy ? null : () => _add(sampleAvs),
              ),
              SizedBox(height: d.gapL),
              if (_busy) const LinearProgressIndicator(),
              BigButton(
                label: l.done,
                icon: Icons.check,
                onPressed: state.draft == null || _busy
                    ? null
                    : () => context.push('/review'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
