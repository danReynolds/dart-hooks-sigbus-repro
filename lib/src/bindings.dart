@ffi.DefaultAsset('package:sigbus_repro/src/bindings.dart')
library;

import 'dart:ffi' as ffi;

@ffi.Native<ffi.Int32 Function()>(symbol: 'sigbus_repro_answer')
external int sigbusReproAnswer();
