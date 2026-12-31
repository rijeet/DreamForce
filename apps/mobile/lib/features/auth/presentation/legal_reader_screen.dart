import 'package:dream_force/features/auth/domain/legal_content.dart';
import 'package:material_ui/material_ui.dart';

/// Shows legal text. With [onAgree], the agree button turns on once the reader
/// reaches the end. Without it, the screen is read-only.
class LegalReaderScreen extends StatefulWidget {
  const LegalReaderScreen({
    required this.title,
    required this.documents,
    this.intro,
    this.onAgree,
    this.secondaryLabel,
    this.onSecondary,
    this.busy = false,
    this.error,
    super.key,
  });

  final String title;
  final List<Map<LegalLanguage, LegalDocument>> documents;
  final String? intro;
  final VoidCallback? onAgree;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool busy;
  final String? error;

  @override
  State<LegalReaderScreen> createState() => _LegalReaderScreenState();
}

class _LegalReaderScreenState extends State<LegalReaderScreen> {
  final _scroll = ScrollController();
  LegalLanguage? _language;
  var _reachedEnd = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _language ??=
        Localizations.localeOf(context).languageCode == 'bn' ||
            View.of(context).platformDispatcher.locale.languageCode == 'bn'
        ? LegalLanguage.bangla
        : LegalLanguage.english;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _check(ScrollMetrics metrics) {
    if (_reachedEnd || metrics.extentAfter > 24) return;
    // Metrics can arrive during layout, when setState is not allowed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_reachedEnd) setState(() => _reachedEnd = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: SegmentedButton<LegalLanguage>(
                segments: const [
                  ButtonSegment(
                    value: LegalLanguage.english,
                    label: Text('English'),
                  ),
                  ButtonSegment(
                    value: LegalLanguage.bangla,
                    label: Text('বাংলা'),
                  ),
                ],
                selected: {_language!},
                onSelectionChanged: (value) {
                  setState(() => _language = value.first);
                  _scroll.jumpTo(0);
                },
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (notification) {
                  _check(notification.metrics);
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    _check(notification.metrics);
                    return false;
                  },
                  child: Scrollbar(
                    controller: _scroll,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.intro != null) ...[
                            Text(widget.intro!, style: text.bodyLarge),
                            const SizedBox(height: 20),
                          ],
                          for (final document in widget.documents) ...[
                            Text(
                              document[_language]!.title,
                              style: text.headlineSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              document[_language]!.updated,
                              style: text.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            for (final paragraph
                                in document[_language]!.paragraphs)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(paragraph),
                              ),
                            const SizedBox(height: 16),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onAgree != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          widget.error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      )
                    else if (!_reachedEnd)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Scroll to the end to agree.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    FilledButton(
                      onPressed: _reachedEnd && !widget.busy
                          ? widget.onAgree
                          : null,
                      child: Text(widget.busy ? 'Saving…' : 'I agree'),
                    ),
                    if (widget.secondaryLabel != null)
                      TextButton(
                        onPressed: widget.busy ? null : widget.onSecondary,
                        child: Text(widget.secondaryLabel!),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
