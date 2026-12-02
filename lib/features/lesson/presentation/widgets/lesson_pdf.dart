import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/security/screen_capture_guard.dart';
import '../../../../core/theme/dirassty_theme.dart';
import '../../../../core/widgets/dirassty/dirassty_widgets.dart';
import '../../../../l10n/app_localizations.dart';
import '../../application/lesson_providers.dart';
import '../../data/lesson_repository.dart';

/// Opens the lesson's PDF (migration 084) in the phone's browser / PDF
/// viewer, where the student can save or share it.
Future<void> openLessonPdf(
  BuildContext context,
  WidgetRef ref,
  LessonPdf pdf,
) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  try {
    final String url =
        await ref.read(lessonRepositoryProvider).lessonPdfDownloadUrl(pdf);
    final bool opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) throw Exception('launch_failed');
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.lessonPdfError)));
  }
}

String _sizeLabel(int? bytes) {
  if (bytes == null) return '';
  if (bytes < 1024 * 1024) return ' · ${(bytes / 1024).ceil()} Ko';
  return ' · ${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
}

/// Opens the lesson's PDF full screen inside the app ([LessonPdfScreen]).
void openLessonPdfInApp(BuildContext context, String lessonId) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LessonPdfScreen(lessonId: lessonId),
    ),
  );
}

/// Top-bar "PDF" button of the lesson viewer — a labelled chip so it's
/// clearly visible; hidden when the lesson has no PDF.
class LessonPdfIconButton extends ConsumerWidget {
  const LessonPdfIconButton({required this.lessonId, super.key});

  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LessonPdf? pdf = ref.watch(lessonPdfProvider(lessonId)).valueOrNull;
    if (pdf == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: DirasstySpace.xs),
      child: ActionChip(
        onPressed: () => openLessonPdfInApp(context, lessonId),
        avatar: const Icon(
          Icons.picture_as_pdf_rounded,
          size: 18,
          color: DirasstyColors.teal,
        ),
        label: Text(
          AppLocalizations.of(context).lessonPdfShort,
          style: context.dirasstyType.label.copyWith(
            color: DirasstyColors.teal,
            fontWeight: FontWeight.w800,
          ),
        ),
        backgroundColor: DirasstyColors.tealTint,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        tooltip: AppLocalizations.of(context).readLessonPdf,
      ),
    );
  }
}

/// "Le cours en PDF" card — highlighted (teal) so it stands out next to
/// the video; opens the in-app reader. Hidden when the lesson has none.
class LessonPdfCard extends ConsumerWidget {
  const LessonPdfCard({required this.lessonId, super.key});

  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LessonPdf? pdf = ref.watch(lessonPdfProvider(lessonId)).valueOrNull;
    if (pdf == null) return const SizedBox.shrink();
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DirasstyType type = context.dirasstyType;
    return Material(
      color: DirasstyColors.tealTint,
      shape: const RoundedRectangleBorder(
        borderRadius: DirasstyRadius.cardR,
        side: BorderSide(color: DirasstyColors.teal, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openLessonPdfInApp(context, lessonId),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(DirasstySpace.lg),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: DirasstyColors.teal,
                  borderRadius: DirasstyRadius.cardR,
                ),
                child: const Icon(
                  Icons.picture_as_pdf_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: DirasstySpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.readLessonPdf,
                      style: type.subheading
                          .copyWith(color: DirasstyColors.tealDark),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${l10n.readLessonPdfSub}${_sizeLabel(pdf.size)}',
                      style: type.label.copyWith(fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: DirasstyColors.teal,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The lesson's PDF pages, scrollable and zoomable, inside the app
/// (pdfx). Used embedded (lesson step without a video) and full screen
/// ([LessonPdfScreen]). Shows a loader, then "page x / n"; an error with
/// a retry when it can't load.
class LessonPdfViewer extends ConsumerStatefulWidget {
  const LessonPdfViewer({required this.lessonId, super.key});

  final String lessonId;

  @override
  ConsumerState<LessonPdfViewer> createState() => _LessonPdfViewerState();
}

class _LessonPdfViewerState extends ConsumerState<LessonPdfViewer> {
  PdfControllerPinch? _controller;
  String? _loadedPath;
  bool _failed = false;
  int _page = 1;
  int _pages = 0;

  void _open(LessonPdf pdf) {
    _controller?.dispose();
    _loadedPath = pdf.path;
    _failed = false;
    _page = 1;
    _pages = 0;
    _controller = PdfControllerPinch(
      document: PdfDocument.openData(
        ref.read(lessonRepositoryProvider).lessonPdfBytes(pdf),
      ),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<LessonPdf?> pdfAsync =
        ref.watch(lessonPdfProvider(widget.lessonId));
    final LessonPdf? pdf = pdfAsync.valueOrNull;
    if (pdf == null) {
      return Center(
        child: pdfAsync.isLoading
            ? const CircularProgressIndicator()
            : Text(l10n.lessonPdfError, textAlign: TextAlign.center),
      );
    }
    if (_loadedPath != pdf.path) _open(pdf);
    if (_failed) {
      return Center(
        child: ErrorState(
          title: l10n.lessonPdfError,
          onRetry: () => setState(() => _open(pdf)),
        ),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: PdfViewPinch(
            controller: _controller!,
            padding: DirasstySpace.sm,
            backgroundDecoration:
                const BoxDecoration(color: DirasstyColors.track),
            onDocumentLoaded: (doc) => setState(() => _pages = doc.pagesCount),
            onPageChanged: (page) => setState(() => _page = page),
            onDocumentError: (_) => setState(() => _failed = true),
            builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
              options: const DefaultBuilderOptions(),
              documentLoaderBuilder: (_) =>
                  const Center(child: CircularProgressIndicator()),
              pageLoaderBuilder: (_) =>
                  const Center(child: CircularProgressIndicator()),
            ),
          ),
        ),
        if (_pages > 1)
          PositionedDirectional(
            bottom: DirasstySpace.md,
            end: DirasstySpace.md,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: DirasstySpace.md,
                vertical: DirasstySpace.xs,
              ),
              decoration: const BoxDecoration(
                color: DirasstyColors.ink,
                borderRadius: DirasstyRadius.pillR,
              ),
              child: Text(
                l10n.pdfPageOf(_page, _pages),
                textDirection: TextDirection.ltr,
                style: context.dirasstyType.label.copyWith(
                  color: Colors.white,
                  fontFamily: 'Inter',
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Full-screen in-app reader: the lesson PDF with a download button (to
/// keep it on the phone). Screenshots are blocked here like the rest of
/// the learning flow.
class LessonPdfScreen extends ConsumerWidget {
  const LessonPdfScreen({required this.lessonId, super.key});

  final String lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final LessonPdf? pdf = ref.watch(lessonPdfProvider(lessonId)).valueOrNull;
    return CaptureProtected(
      child: Scaffold(
        backgroundColor: DirasstyColors.background,
        appBar: AppBar(
          backgroundColor: DirasstyColors.background,
          title: Text(l10n.readLessonPdf),
          actions: [
            if (pdf != null)
              IconButton(
                onPressed: () => openLessonPdf(context, ref, pdf),
                icon: const Icon(Icons.download_rounded),
                tooltip: l10n.downloadLessonPdf,
              ),
          ],
        ),
        body: SafeArea(child: LessonPdfViewer(lessonId: lessonId)),
      ),
    );
  }
}
