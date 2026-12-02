import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/config/app_environment.dart';

class TurnstileChallenge extends StatefulWidget {
  const TurnstileChallenge({super.key, required this.onToken});
  final ValueChanged<String?> onToken;

  @override
  State<TurnstileChallenge> createState() => _TurnstileChallengeState();
}

class _TurnstileChallengeState extends State<TurnstileChallenge> {
  WebViewController? _controller;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final origin = Uri.tryParse(AppEnvironment.turnstileOrigin);
    if (!AppEnvironment.turnstileEnabled || origin == null || origin.host.isEmpty || origin.scheme != 'https') {
      setState(() => _problem = 'Turnstile is not configured. Add TURNSTILE_SITE_KEY and a verified HTTPS TURNSTILE_ORIGIN.');
      return;
    }
    if (!{TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform)) {
      setState(() => _problem = 'Turnstile verification is currently available on Android, iOS and macOS builds.');
      return;
    }
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel('TurnstileResult', onMessageReceived: (message) {
        final value = message.message.trim();
        if (mounted) widget.onToken(value.isEmpty || value == 'expired' || value == 'error' ? null : value);
      })
      ..setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) setState(() => _problem = 'Could not load the security challenge. Check your connection and try again.');
        },
      ));
    final html = '''<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:8px;background:transparent;font-family:Arial,sans-serif}#widget{min-height:70px}</style><script>
      function turnstileReady(){turnstile.render('#widget',{sitekey:'${AppEnvironment.turnstileSiteKey}',callback:function(token){TurnstileResult.postMessage(token);},'expired-callback':function(){TurnstileResult.postMessage('expired');},'error-callback':function(){TurnstileResult.postMessage('error');}});}
      </script><script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=turnstileReady&render=explicit" async defer></script></head><body><div id="widget"></div></body></html>''';
    try {
      await controller.loadHtmlString(html, baseUrl: origin.toString());
      if (mounted) setState(() => _controller = controller);
    } catch (_) {
      if (mounted) setState(() => _problem = 'The security challenge could not be initialized.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_problem != null) return Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (AppEnvironment.turnstileEnabled) TextButton.icon(onPressed: () { setState(() { _problem = null; _controller = null; }); _initialize(); }, icon: const Icon(Icons.refresh), label: const Text('Retry security challenge')),
    ]));
    final controller = _controller;
    if (controller == null) return const SizedBox(height: 86, child: Center(child: CircularProgressIndicator()));
    return SizedBox(height: 86, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: WebViewWidget(controller: controller)));
  }
}
