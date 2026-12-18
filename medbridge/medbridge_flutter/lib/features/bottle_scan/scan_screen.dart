import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:med_ui/med_ui.dart';

import '../../core/label_ocr/label_ocr.dart' as web_ocr;
import '../../core/services.dart';
import '../../core/services/camera_outcome.dart';
import '../../core/services/device_services.dart';
import 'scan_flow_notifier.dart';

/// Scan bottle (F3, A13.4). On phones: camera viewfinder, barcode first,
/// multi-frame OCR while the bottle turns. In the browser: a photo of the
/// label read on the device (the text lands in the editable box for the
/// person to check), "Type it instead", and synthetic sample bottles.
/// Images are never uploaded or stored.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _typed = TextEditingController();
  bool _busy = false;
  CameraOutcome? _outcome;
  bool _webReading = false;
  bool _webFailed = false;

  /// Browser reading progress 0–1, or `null` while the text reader loads.
  double? _webProgress;

  @override
  void initState() {
    super.initState();
    // A new visit to this screen is a new bottle.
    Future.microtask(() => ref.read(scanFlowProvider.notifier).reset());
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _read(List<String> lines) async {
    await ref.read(hapticsProvider).tick();
    // Simulate the rotating-bottle frames (A7.2): three reads of the label.
    await ref.read(scanFlowProvider.notifier).read([lines, lines, lines]);
    if (mounted) await context.push('/scan/confirm');
  }

  Future<void> _photo() async {
    setState(() {
      _busy = true;
      _outcome = null;
    });
    final outcome = await ref.read(scanFlowProvider.notifier).capturePhoto();
    if (outcome == CameraOutcome.read) await ref.read(hapticsProvider).tick();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  /// Browser only: reads a label photo into the text box. Not auto-submitted:
  /// OCR of a curved label is noisy, so the person checks the text first.
  Future<void> _webPhoto() async {
    final outcome = await ref
        .read(web_ocr.labelOcrProvider)
        .pickAndRead(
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
          _typed.text = lines.join('\n');
        case web_ocr.OcrCancelled():
          break;
        case web_ocr.OcrFailed():
          _webFailed = true;
      }
    });
  }

  Future<void> _readPhotos() async {
    await ref.read(scanFlowProvider.notifier).readFrames();
    if (mounted) await context.push('/scan/confirm');
  }

  @override
  Widget build(BuildContext context) {
    final l = MedL10n.of(context);
    final d = MedDims.of(context);
    final canPhoto = ref.watch(bottleCameraProvider).isAvailable;
    final frames = ref.watch(scanFlowProvider.select((s) => s.frames.length));
    final message = _outcome == null ? null : cameraMessage(l, _outcome!);
    return Scaffold(
      appBar: AppBar(title: Text(l.tabScan)),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: d.maxContentWidth),
          child: ListView(
            padding: EdgeInsetsDirectional.all(d.gapM),
            children: [
              Text(l.scanHint, style: Theme.of(context).textTheme.titleMedium),
              SizedBox(height: d.gapM),
              if (canPhoto) ...[
                BigButton(
                  label: frames == 0 ? l.takeLabelPhoto : l.takeAnotherPhoto,
                  icon: Icons.photo_camera,
                  secondary: frames > 0,
                  onPressed: _busy ? null : _photo,
                ),
                SizedBox(height: d.gapS),
                if (frames > 0) ...[
                  Text(l.photosRead(frames)),
                  SizedBox(height: d.gapS),
                  BigButton(
                    label: l.readLabel,
                    icon: Icons.check,
                    onPressed: _busy ? null : _readPhotos,
                  ),
                  SizedBox(height: d.gapS),
                ],
                if (_busy) const LinearProgressIndicator(),
                if (message != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                SizedBox(height: d.gapL),
              ],
              if (!canPhoto &&
                  ref.watch(web_ocr.labelOcrProvider).available) ...[
                BigButton(
                  label: !_webReading
                      ? l.scanPhoto
                      : _webProgress == null
                      ? l.scanReading
                      : l.scanReadingPercent((_webProgress! * 100).round()),
                  icon: Icons.photo_camera,
                  onPressed: _webReading ? null : _webPhoto,
                ),
                SizedBox(height: d.gapS),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _webFailed
                        ? l.scanPhotoFailed
                        : _webReading && _webProgress == null
                        ? l.scanPreparing
                        : l.scanPhotoHint,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                SizedBox(height: d.gapL),
              ],
              Text(
                l.typeItInstead,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SizedBox(height: d.gapS),
              TextField(
                controller: _typed,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText:
                      'atorvastatin 40 mg tablet\nTake 1 tablet by mouth at bedtime',
                ),
              ),
              SizedBox(height: d.gapS),
              BigButton(
                label: l.continueLabel,
                onPressed: () {
                  final lines = _typed.text
                      .split('\n')
                      .where((s) => s.trim().isNotEmpty)
                      .toList();
                  if (lines.isNotEmpty) _read(lines);
                },
              ),
              SizedBox(height: d.gapL),
              Text(
                'Sample bottles (synthetic)',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SizedBox(height: d.gapS),
              for (final (drug, sig) in sampleBottles)
                Card(
                  margin: EdgeInsetsDirectional.only(bottom: d.gapS),
                  child: ListTile(
                    minTileHeight: d.minTarget,
                    leading: const Icon(Icons.medication),
                    title: Text(drug),
                    subtitle: Text(sig),
                    onTap: () => _read([drug, sig]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
