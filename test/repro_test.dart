// Minimal reproduction for: hooks_runner copies cached native asset in
// place on every `dart run`, killing any process that has it mmap'd.
//
// Run with:
//   dart test test/repro_test.dart --enable-experiment=native-assets
//
// On Linux this fails with exit code 135 ("Bus error (core dumped)")
// partway through the test. On macOS it runs to completion.

import 'dart:io';

import 'package:sigbus_repro/sigbus_repro.dart' as ffi;
import 'package:test/test.dart';

String _libPath() {
  if (Platform.isLinux) return '.dart_tool/lib/libhello.so';
  if (Platform.isMacOS) return '.dart_tool/lib/libhello.dylib';
  throw UnsupportedError('Repro is Linux/macOS only.');
}

Future<String> statSo() async {
  final path = _libPath();
  // GNU stat (Linux) vs BSD stat (macOS) use different flags.
  var r = await Process.run('stat', ['-c', '%i %s %Y', path]);
  if (r.exitCode != 0) {
    r = await Process.run('stat', ['-f', '%i %z %m', path]);
  }
  return r.stdout.toString().trim();
}

void main() {
  test('parent survives a subprocess `dart run` of the same package', () async {
    // 1. Warm the hook so the .so is built and copied to .dart_tool/lib/.
    final warmup = await Process.run(
      Platform.resolvedExecutable,
      [
        'run',
        '--enable-experiment=native-assets',
        'test/peer.dart',
      ],
    );
    expect(warmup.exitCode, 0,
        reason: 'warmup stderr: ${warmup.stderr}');

    final before = await statSo();
    print('[before FFI load]   $before');

    // 2. Load the .so via FFI in this process.
    expect(ffi.sigbusReproAnswer(), 42);

    final afterLoad = await statSo();
    print('[after FFI load]    $afterLoad');

    // 3. Spawn a subprocess that `dart run`s something from this same
    //    package. The hooks framework rewrites .dart_tool/lib/libhello.so
    //    at the same inode — and this process (which has it mmap'd) dies
    //    with SIGBUS on Linux before Process.run even returns.
    final subprocess = await Process.run(
      Platform.resolvedExecutable,
      [
        'run',
        '--enable-experiment=native-assets',
        'test/peer.dart',
      ],
    );
    expect(subprocess.exitCode, 0,
        reason: 'subprocess stderr: ${subprocess.stderr}');

    final afterSubprocess = await statSo();
    print('[after subprocess]  $afterSubprocess');

    // Touch the loaded library again. If the framework rewrote the .so
    // in place while we had it mmap'd, this read hits a torn-out page
    // and the kernel kills us (SIGBUS on x86_64, SIGSEGV on arm64).
    // On a correct framework this is just another function call.
    for (var i = 0; i < 10; i++) {
      expect(ffi.sigbusReproAnswer(), 42);
    }

    // Parse stat output "<inode> <size> <mtime>" and compare.
    final beforeInode = before.split(' ').first;
    final afterInode = afterSubprocess.split(' ').first;
    final beforeMtime = before.split(' ').last;
    final afterMtime = afterSubprocess.split(' ').last;

    if (beforeInode == afterInode && beforeMtime != afterMtime) {
      fail('Framework rewrote the .so at the same inode: '
          'before=$before after=$afterSubprocess. '
          'This is what causes SIGBUS on Linux when a process has the '
          'file mmap\'d via FFI.');
    }
  });
}
