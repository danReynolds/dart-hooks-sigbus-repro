// Loads the native library and prints "OK". Invoked as a subprocess by
// repro_test.dart — it's the subprocess spawn that triggers the framework
// to re-copy the .so and kills the parent with SIGBUS on Linux.
import 'package:sigbus_repro/sigbus_repro.dart' as ffi;

void main() {
  print('peer answer=${ffi.sigbusReproAnswer()}');
}
