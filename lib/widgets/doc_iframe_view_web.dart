import 'dart:js_interop';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

@JS('openfoodDocs.createIframe')
external JSObject _jsCreateDocIframe(JSString url);

@JS('openfoodDocs.scrollTo')
external JSBoolean _jsScrollDocsTo(JSString sectionId);

@JS('openfoodDocs.printDocs')
external JSBoolean _jsPrintDocs();

bool scrollDocsToSection(String sectionId) {
  try {
    return _jsScrollDocsTo(sectionId.toJS).toDart;
  } catch (_) {
    return false;
  }
}

bool printDocsFrame() {
  try {
    return _jsPrintDocs().toDart;
  } catch (_) {
    return false;
  }
}

class DocIframeView extends StatefulWidget {
  final String url;

  const DocIframeView({super.key, required this.url});

  @override
  State<DocIframeView> createState() => _DocIframeViewState();
}

class _DocIframeViewState extends State<DocIframeView> {
  static final Set<String> _registeredViews = <String>{};
  late final String _viewType;

  @override
  void initState() {
    super.initState();
    _viewType = 'openfood-docs-${widget.url.hashCode}';
    if (!_registeredViews.contains(_viewType)) {
      _registeredViews.add(_viewType);
      final targetUrl = widget.url;
      ui_web.platformViewRegistry.registerViewFactory(
        _viewType,
        (int viewId) => _jsCreateDocIframe(targetUrl.toJS),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
