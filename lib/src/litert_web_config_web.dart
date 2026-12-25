import 'package:flutter_litert/flutter_litert.dart';

bool _configured = false;

/// Points LiteRT.js to the self-hosted runtime and WASM binaries bundled under
/// `web/litertjs/` so inference runs without any runtime CDN or network fetch.
void configureLocalLiteRtRuntime() {
  if (_configured) return;
  _configured = true;
  configureLiteRtWebLoader(
    moduleUrl: Uri.base.resolve('litertjs/index.js').toString(),
    wasmUrl: Uri.base.resolve('litertjs/wasm/').toString(),
  );
}
